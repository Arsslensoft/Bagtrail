import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ids.dart';
import '../../../core/providers.dart';
import '../camera/types.dart';
import '../location.dart';
import '../models.dart';
import '../photo_store.dart';
import '../store.dart';
import '../video_store.dart';

/// Keeps what the camera captured: the bytes in the photo or video store,
/// unchanged, and their description in the record.
class GuardMedia {
  GuardMedia(this._photos, this._videos, this._store, {this.now = DateTime.now});

  final GuardPhotoStore _photos;
  final GuardVideoStore _videos;
  final GuardStore _store;

  /// The clock, which tests fix.
  final DateTime Function() now;

  /// [fix] goes with the photo or video only while it is fresh.
  GeoFix? _freshFix(GeoFix? fix) => isFresh(fix, now: now()) ? fix : null;

  /// Stores a captured photo's bytes, unchanged, and describes it for the record.
  Future<GuardPhoto> storePhoto(PhotoKind kind, CapturedMedia media, GeoFix? fix) async {
    final id = generateId();
    await _photos.savePhoto(id, media.bytes);
    return GuardPhoto(
      id: id,
      kind: kind,
      takenAt: media.takenAt,
      sha256: media.sha256,
      source: media.source,
      originalSha256: media.originalSha256,
      exifTakenAt: media.exifTakenAt,
      location: _freshFix(fix),
    );
  }

  /// Keeps a photo taken at the desk with its bag's evidence.
  Future<GuardRecord> keepBagPhoto(String tripId, String luggageId, PhotoKind kind, CapturedMedia media, GeoFix? fix) async =>
      _store.addBagPhoto(tripId, luggageId, await storePhoto(kind, media, fix));

  /// Keeps a video taken at the desk with its bag's evidence.
  Future<GuardRecord> keepBagVideo(String tripId, String luggageId, CapturedMedia media, GeoFix? fix) async {
    final id = generateId();
    await _videos.saveVideo(id, media.bytes, media.mimeType);
    return _store.addBagVideo(
      tripId,
      luggageId,
      GuardVideo(
        id: id,
        takenAt: media.takenAt,
        sha256: media.sha256,
        mimeType: media.mimeType,
        durationS: media.durationS,
        bytes: media.bytes.length,
        source: media.source,
        location: _freshFix(fix),
      ),
    );
  }
}

final guardMediaProvider = Provider<GuardMedia>(
  (ref) => GuardMedia(
    ref.watch(guardPhotoStoreProvider),
    ref.watch(guardVideoStoreProvider),
    ref.watch(guardStoreProvider),
    now: ref.watch(clockProvider),
  ),
);
