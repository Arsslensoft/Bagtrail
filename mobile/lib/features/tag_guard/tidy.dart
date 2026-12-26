/// Tag guard's tidying up: a record deleted goes with its photos, videos
/// and report files. A record whose trip is gone is kept once it has been
/// sealed: it is evidence, and only the traveller deletes it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../data/trips_repository.dart';
import '../app_lock/app_lock.dart';
import 'models.dart';
import 'photo_store.dart';
import 'share.dart';
import 'store.dart';
import 'video_store.dart';

/// Whether [record] holds evidence that must outlive its trip: a seal, made
/// at home, at the desk or at the carousel and current or not. A draft never
/// sealed holds none.
bool holdsEvidence(GuardRecord record) => record.seals.isNotEmpty || record.arrivalSeal != null;

/// Deletes tag guard records with everything they refer to.
class GuardCleanup {
  GuardCleanup({required this.records, required this.store, required this.photos, required this.videos, required this.deleteReports});

  final RecordStore records;
  final GuardStore store;
  final GuardPhotoStore photos;
  final GuardVideoStore videos;

  /// Deletes the report files the record was written to for the share sheet.
  final ReportFileDeleter deleteReports;

  /// Deletes [tripId]'s record, its photos and videos, and its report files.
  /// Only for the traveller's own choice to delete: the record goes even
  /// when sealed.
  Future<void> deleteRecord(String tripId) {
    final deleted = store.deleteGuardRecord(tripId);
    return Future.wait([photos.deletePhotos(deleted.photoIds), videos.deleteVideos(deleted.videos), deleteReports(tripId)]);
  }

  /// Deletes the drafts of trips that are gone: deleted on another phone
  /// that shares them, say, or before trips took their record with them. A
  /// record that [holdsEvidence] stays, with its photos and videos, whoever
  /// deleted the trip: the traveller can still open it from the trip's tag
  /// guard page ([orphanedGuardRecordsProvider]), send it, and delete it. Nothing goes while the trips can't be
  /// read, locked or damaged, since they then say nothing about which are
  /// gone.
  Future<void> deleteOrphans() async {
    final trips = records.readJson(StorageKeys.trips);
    if (trips is! List) return;
    final kept = {for (final trip in TripsRepository(records).trips()) trip.id};
    await Future.wait([
      for (final tripId in store.guardRecordTripIds())
        if (!kept.contains(tripId) && !holdsEvidence(store.getGuardRecord(tripId))) deleteRecord(tripId),
    ]);
  }
}

final guardCleanupProvider = Provider<GuardCleanup>(
  (ref) => GuardCleanup(
    records: ref.watch(recordStoreProvider),
    store: ref.watch(guardStoreProvider),
    photos: ref.watch(guardPhotoStoreProvider),
    videos: ref.watch(guardVideoStoreProvider),
    deleteReports: ref.watch(reportFileDeleterProvider),
  ),
);

/// The records whose trip is gone from this phone but which stay, since
/// they [holdsEvidence], last changed first. Empty while the trips can't be
/// read. Each opens on its trip's tag guard page, which shows a record
/// without its trip.
final orphanedGuardRecordsProvider = Provider<List<GuardRecord>>((ref) {
  watchRecords(ref, [StorageKeys.tagGuard, StorageKeys.trips]);
  final records = ref.watch(recordStoreProvider);
  if (records.readJson(StorageKeys.trips) is! List) return const [];
  final trips = {for (final trip in ref.watch(tripsProvider)) trip.id};
  final store = ref.watch(guardStoreProvider);
  return [
    for (final tripId in store.guardRecordTripIds())
      if (!trips.contains(tripId)) store.getGuardRecord(tripId),
  ].where(holdsEvidence).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
});

/// Keeps tag guard in step with the trips: deletes the drafts of trips that
/// are gone, as the app starts and whenever the trips change. Not until the
/// app is unlocked, since the records stay sealed until then. Watch it once,
/// at the root of the app.
final guardTidyProvider = Provider<void>((ref) {
  final lock = ref.watch(appLockProvider);
  final cleanup = ref.watch(guardCleanupProvider);
  void tidy() {
    if (!lock.locked) unawaited(cleanup.deleteOrphans());
  }

  var locked = lock.locked;
  void changed() {
    if (locked && !lock.locked) tidy();
    locked = lock.locked;
  }

  lock.addListener(changed);
  ref.onDispose(() => lock.removeListener(changed));
  ref.listen(tripsProvider, (_, _) => tidy());
  tidy();
});
