import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/keys.dart';
import '../../data/trips_repository.dart';
import '../../router.dart';
import '../app_lock/app_lock.dart';
import '../departure_board/board_sync.dart';
import '../departure_board/live_activity.dart';
import '../departure_board/trip_reminders.dart';
import '../tag_guard/reminders.dart';
import '../tag_guard/sign.dart';

/// Thrown by [DataDeleter.deleteLocalData] when some files stayed.
class DeleteDataError implements Exception {
  const DeleteDataError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Deletes what the app keeps, for "Delete all data" in settings.
class DataDeleter {
  DataDeleter({
    required this.storage,
    required this.reminders,
    required this.lock,
    required this.tripReminders,
    required this.board,
    required this.activities,
    required this.deleteSigningKey,
  });

  final AppStorage storage;
  final GuardReminders reminders;
  final AppLock lock;
  final TripReminders tripReminders;
  final BoardWriter board;
  final FlightActivityController activities;

  /// Deletes the key tag guard signs its seals with, which outlives the
  /// app's own files, and on iOS the app.
  final Future<void> Function() deleteSigningKey;

  /// Deletes everything the app keeps but its look: trips, bags, lists,
  /// claim packs and tag guard records, their photos and videos, shared
  /// files, scheduled reminders, the widgets' board and the Live Activity.
  /// Turns the app lock off, with nothing left to protect.
  Future<void> deleteLocalData() async {
    // With no trips, this cancels tag guard's airport reminders and schedules none.
    await reminders.syncReminders(const []);
    // And the trip reminders, the countdown on screen, the Live Activity and the widgets' board.
    await tripReminders.cancelAll(TripsRepository(storage.records).trips());
    await activities.end();
    await board.clear();
    await storage.records.clear(keep: StorageKeys.keptOnDelete);
    final results = await Future.wait([
      for (final job in [
        storage.itemPhotos.deleteAll,
        storage.claimPhotos.deleteAll,
        storage.guardPhotos.deleteAll,
        storage.guardVideos.deleteAll,
        storage.deleteSharedFiles,
        // Plain copies plugins left: files shared, photos picked or taken.
        storage.deletePluginCaches,
        deleteSigningKey,
      ])
        job().then(
          (_) => true,
          onError: (Object err) {
            debugPrint('Could not delete: $err');
            return false;
          },
        ),
    ]);
    if (results.contains(false)) throw const DeleteDataError('Some of it could not be deleted. Try again.');
    if (lock.enabled) await lock.turnOffAfterDelete();
  }
}

final dataDeleterProvider = Provider<DataDeleter>(
  (ref) => DataDeleter(
    storage: ref.watch(appStorageProvider),
    reminders: ref.watch(guardRemindersProvider),
    lock: ref.watch(appLockProvider),
    tripReminders: ref.watch(tripRemindersProvider),
    board: ref.watch(boardWriterProvider),
    activities: ref.watch(flightActivityControllerProvider),
    deleteSigningKey: ref.watch(guardSignerProvider).deleteKey,
  ),
);

/// Starts the app afresh on the trips screen, so nothing deleted is still on show.
void restartApp(BuildContext context) => context.go(Routes.home);
