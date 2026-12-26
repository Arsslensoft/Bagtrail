import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/features/tag_guard/camera/exif.dart';
import 'package:bagtrail/features/tag_guard/camera/types.dart';
import 'package:bagtrail/features/tag_guard/hash.dart';
import 'package:bagtrail/features/tag_guard/sha256.dart';
import 'package:bagtrail/utils/pick_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _now = '2026-10-14T08:15:30.000Z';

/// The start of a JPEG: FF D8 FF E0 00 10.
final _kept = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);

PickedMedia _file(String name, List<int> bytes, String mimeType) =>
    PickedMedia(bytes: Uint8List.fromList(bytes), name: name, mimeType: mimeType, path: '/picked/$name');

Never _unexpected([Object? _]) => throw StateError('Should not be called');

void main() {
  group('videoMimeTypeOf', () {
    // Replaces pickVideoMimeType: the camera plugin picks the container, and says which by the file it writes.
    test('names what the phone recorded from the file it wrote', () {
      expect(videoMimeTypeOf('/tmp/REC_0001.mp4'), 'video/mp4');
      expect(videoMimeTypeOf('/tmp/REC_0001.MOV'), 'video/quicktime');
      expect(videoMimeTypeOf('/tmp/clip.webm'), 'video/webm');
      expect(videoMimeTypeOf('/tmp/clip'), 'video/mp4');
    });
  });

  group('baseMimeType', () {
    test('drops codec parameters', () {
      expect(baseMimeType('video/mp4;codecs=avc1'), 'video/mp4');
      expect(baseMimeType('video/webm; codecs="vp8, opus"'), 'video/webm');
      expect(baseMimeType('Video/MP4'), 'video/mp4');
      expect(baseMimeType('image/jpeg'), 'image/jpeg');
    });
  });

  group('mediaFromRecording', () {
    test('keeps the clip and fingerprints exactly those bytes', () async {
      final clip = Uint8List.fromList([1, 2, 3, 4, 5]);
      final media = await mediaFromRecording(clip, mimeType: 'video/webm;codecs=vp9', takenAt: _now, durationMs: 12345);

      expect(media.kind, MediaKind.video);
      expect(media.mimeType, 'video/webm');
      expect(media.source, MediaSource.camera);
      expect(media.takenAt, _now);
      expect(media.durationS, 12.3);
      expect(media.bytes, clip);
      expect(media.sha256, await sha256Hex(clip));
    });

    test('rounds the length to a tenth of a second', () async {
      Future<double?> length(int ms) async =>
          (await mediaFromRecording(Uint8List.fromList([1]), mimeType: 'video/mp4', takenAt: _now, durationMs: ms)).durationS;
      expect(await length(20000), 20);
      expect(await length(2960), 3);
      expect(await length(7449), 7.4);
    });

    test('fingerprints a long clip the same way, off the UI thread', () async {
      final clip = Uint8List.fromList(List.generate(3 << 20, (i) => i % 251));
      final media = await mediaFromRecording(clip, mimeType: 'video/mp4', takenAt: _now, durationMs: 20000);
      expect(media.sha256, sha256HexSync(clip));
    });
  });

  group('mediaFromPhoto', () {
    test('keeps a photo from the camera exactly as taken, with its size', () async {
      final jpeg = img.encodeJpg(img.Image(width: 1920, height: 1080), quality: 80);

      final media = await mediaFromPhoto(jpeg, takenAt: _now);

      expect(media.kind, MediaKind.photo);
      expect(media.source, MediaSource.camera);
      expect(media.mimeType, 'image/jpeg');
      expect(media.takenAt, _now);
      expect(media.bytes, jpeg);
      expect(media.sha256, await sha256Hex(jpeg));
      expect((media.width, media.height), (1920, 1080));
    });

    test('scales a bigger photo down to 1920 pixels and fingerprints the kept bytes', () async {
      final jpeg = img.encodeJpg(img.Image(width: 4000, height: 3000), quality: 80);

      final media = await mediaFromPhoto(jpeg, takenAt: _now);

      expect((media.width, media.height), (1920, 1440));
      expect(media.bytes, isNot(jpeg));
      expect(media.sha256, await sha256Hex(media.bytes));
    });

    test('keeps bytes whose size it cannot read', () async {
      final media = await mediaFromPhoto(_kept, takenAt: _now);
      expect(media.bytes, _kept);
      expect(media.width, isNull);
    });
  });

  group('jpegSize', () {
    test('reads the frame header, past the other segments', () {
      final jpeg = img.encodeJpg(img.Image(width: 37, height: 21));
      expect(jpegSize(jpeg), (37, 21));
      expect(jpegSize(Uint8List.fromList([1, 2, 3, 4])), isNull);
    });
  });

  group('mediaFromFile', () {
    test('keeps a re-encoded photo, with the hash and EXIF of the file as picked', () async {
      final picked = [0xff, 0xd8, 0xff, 0xe1, 9, 9, 9, 0xff, 0xd9];
      final file = _file('IMG_0042.jpg', picked, 'image/jpeg');
      Uint8List? prepared;
      Uint8List? read;

      final media = await mediaFromFile(
        file,
        takenAt: _now,
        preparePhoto: (bytes) async {
          prepared = bytes;
          return _kept;
        },
        exif: (bytes) {
          read = bytes;
          return const ExifInfo(takenAt: '2026-10-13T07:58:12+02:00', camera: 'Apple iPhone 15');
        },
        videoLength: _unexpected,
      );

      expect(media.kind, MediaKind.photo);
      expect(media.mimeType, 'image/jpeg');
      expect(media.source, MediaSource.file);
      expect(media.takenAt, _now);
      expect(media.exifTakenAt, '2026-10-13T07:58:12+02:00');
      expect(media.exifCamera, 'Apple iPhone 15');
      expect(media.bytes, _kept);
      expect(media.sha256, await sha256Hex(_kept));
      expect(media.originalSha256, await sha256Hex(picked));
      expect(read, picked);
      expect(prepared, picked);
    });

    test('keeps a picked video exactly as it is', () async {
      final picked = [0x1a, 0x45, 0xdf, 0xa3, 1, 2, 3];
      final file = _file('clip.webm', picked, 'video/webm');

      final media = await mediaFromFile(file, takenAt: _now, preparePhoto: _unexpected, exif: _unexpected, videoLength: (_) async => null);

      final hash = await sha256Hex(picked);
      expect(media.kind, MediaKind.video);
      expect(media.mimeType, 'video/webm');
      expect(media.source, MediaSource.file);
      expect(media.takenAt, _now);
      expect(media.sha256, hash);
      expect(media.originalSha256, hash);
      expect(media.bytes, picked);
      // Without a video plugin, the length can't be read.
      expect(media.durationS, isNull);
    });

    test('keeps a picked video when its length cannot be read at all', () async {
      final media = await mediaFromFile(
        _file('clip.mp4', [1, 2], 'video/mp4'),
        takenAt: _now,
        preparePhoto: _unexpected,
        exif: _unexpected,
        videoLength: (_) => Future.error(StateError('no player')),
      );
      expect(media.durationS, isNull);
    });

    group('where the platform can read a video', () {
      test('records its length', () async {
        PickedMedia? asked;
        final media = await mediaFromFile(
          _file('IMG_0043.mp4', [1, 2, 3], 'video/mp4'),
          takenAt: _now,
          preparePhoto: _unexpected,
          exif: _unexpected,
          videoLength: (file) async {
            asked = file;
            return 7.46;
          },
        );
        expect(media.durationS, 7.5);
        expect(asked?.path, '/picked/IMG_0043.mp4');
      });

      test('leaves the length out when the file does not say', () async {
        final media = await mediaFromFile(
          _file('clip.webm', [1], 'video/webm'),
          takenAt: _now,
          preparePhoto: _unexpected,
          exif: _unexpected,
          videoLength: (_) async => double.infinity,
        );
        expect(media.durationS, isNull);
      });
    });
  });

  group('readVideoLength', () {
    test('says nothing for a file the picker left nowhere', () async {
      final file = PickedMedia(bytes: Uint8List(1), name: 'clip.mp4', mimeType: 'video/mp4');
      expect(await readVideoLength(file), isNull);
    });
  });

  group('discardPickedCopy', () {
    test("deletes the picker's copy in the app's own folders once read, and leaves the phone's files alone", () async {
      final root = Directory.systemTemp.createTempSync('picked');
      addTearDown(() => root.deleteSync(recursive: true));
      final own = Directory('${root.path}/cache')..createSync();
      final copy = File('${own.path}/image_picker_1.jpg')..writeAsBytesSync(_kept);
      final phones = File('${root.path}/DCIM/IMG_0042.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync(_kept);
      PickedMedia picked(String? path) => PickedMedia(bytes: _kept, name: 'IMG_0042.jpg', mimeType: 'image/jpeg', path: path);

      await discardPickedCopy(picked(copy.path), [own]);
      await discardPickedCopy(picked(phones.path), [own]);
      await discardPickedCopy(picked('${own.path}/../DCIM/IMG_0042.jpg'), [own]);
      await discardPickedCopy(picked(null), [own]);
      await discardPickedCopy(picked('${own.path}/gone.jpg'), [own]);

      expect(copy.existsSync(), isFalse);
      expect(phones.existsSync(), isTrue);
    });
  });
}
