import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/tag_guard/camera/types.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/video_store.dart';
import 'package:bagtrail/features/tag_guard/wizard/media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/test_app.dart';

final photo = CapturedMedia(
  kind: MediaKind.photo,
  bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
  mimeType: 'image/jpeg',
  sha256: 'ab' * 32,
  takenAt: '2026-10-15T07:58:00.000Z',
  source: MediaSource.file,
  originalSha256: 'cd' * 32,
  exifTakenAt: '2026-10-15T09:57:00+02:00',
);

final clip = CapturedMedia(
  kind: MediaKind.video,
  bytes: Uint8List.fromList([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70]),
  mimeType: 'video/quicktime',
  sha256: 'ef' * 32,
  takenAt: '2026-10-15T07:59:00.000Z',
  source: MediaSource.file,
  durationS: 4.2,
);

// The test clock is 08:00 UTC.
const fresh = GeoFix(lat: 1, lon: 2, accuracyM: 5, at: '2026-10-15T07:57:00.000Z');
const stale = GeoFix(lat: 1, lon: 2, accuracyM: 5, at: '2026-10-15T07:50:00.000Z');

void main() {
  late ProviderContainer container;
  late AppStorage storage;
  late GuardMedia media;

  setUp(() {
    storage = memoryStorage();
    container = ProviderContainer(overrides: testOverrides(storage: storage));
    addTearDown(container.dispose);
    media = container.read(guardMediaProvider);
  });

  test('keeps a photo as it was captured, with where it was taken while that is fresh', () async {
    final kept = await media.storePhoto(PhotoKind.scale, photo, fresh);

    expect(await container.read(guardPhotoStoreProvider).loadPhoto(kept.id), photo.bytes);
    expect(kept.toJson()..remove('id'), {
      'kind': 'scale',
      'takenAt': '2026-10-15T07:58:00.000Z',
      'sha256': 'ab' * 32,
      'source': 'file',
      'originalSha256': 'cd' * 32,
      'exifTakenAt': '2026-10-15T09:57:00+02:00',
      'location': fresh.toJson(),
    });
    expect((await media.storePhoto(PhotoKind.bag, photo, stale)).location, isNull);
  });

  test("adds photos and videos to the bag's evidence", () async {
    await media.keepBagPhoto('trip-1', 'bag-1', PhotoKind.bag, photo, null);
    final record = await media.keepBagVideo('trip-1', 'bag-1', clip, fresh);

    final bag = record.bags.single;
    expect(bag.photos.single.kind, PhotoKind.bag);
    final video = bag.videos!.single;
    expect(video.toJson()..remove('id'), {
      'takenAt': '2026-10-15T07:59:00.000Z',
      'sha256': 'ef' * 32,
      'mimeType': 'video/quicktime',
      'durationS': 4.2,
      'bytes': 8,
      'source': 'file',
      'location': fresh.toJson(),
    });
    expect(await container.read(guardVideoStoreProvider).loadVideo(video.id, 'video/quicktime'), clip.bytes);
    expect(await storage.guardVideos.listIds(extension: 'mov'), [video.id]);
    expect([for (final event in record.events) event.type], ['photo-added', 'video-added']);
  });
}
