import 'dart:typed_data';

import 'package:bagtrail/utils/pick_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../fakes/fake_media_picker.dart';

Uint8List _bytes(List<int> bytes) => Uint8List.fromList(bytes);

/// Records how it was asked, and hands back [file].
class _FakeImagePicker extends ImagePicker {
  _FakeImagePicker(this.file);

  final XFile? file;
  final calls = <String>[];

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    calls.add('image ${source.name} $maxWidth $maxHeight $imageQuality $requestFullMetadata ${preferredCameraDevice.name}');
    return file;
  }

  @override
  Future<XFile?> pickVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async {
    calls.add('video ${source.name} $maxDuration');
    return file;
  }
}

void main() {
  group('mimeTypeOf', () {
    test('takes what the picker says, without parameters', () {
      expect(mimeTypeOf('IMG_0042', reported: 'image/HEIC'), 'image/heic');
      expect(mimeTypeOf('clip.mp4', reported: 'video/webm; codecs=vp9'), 'video/webm');
    });

    test('goes by the extension otherwise', () {
      expect(mimeTypeOf('IMG_0042.JPG'), 'image/jpeg');
      expect(mimeTypeOf('IMG_0043.MOV'), 'video/quicktime');
      expect(mimeTypeOf('trip.json'), 'application/json');
      expect(mimeTypeOf('IMG_0044.heic'), 'image/heic');
    });

    test('looks at the first bytes when the name says nothing', () {
      expect(mimeTypeOf('image', bytes: _bytes([0xff, 0xd8, 0xff, 0xe0])), 'image/jpeg');
      expect(mimeTypeOf('blob', bytes: _bytes([1, 2, 3])), 'application/octet-stream');
      expect(mimeTypeOf('blob'), 'application/octet-stream');
    });
  });

  group('sniffMimeType', () {
    test('knows the formats phones save photos and clips in', () {
      String? sniff(List<int> bytes) => sniffMimeType(_bytes(bytes));
      List<int> iso(String brand) => [0, 0, 0, 0x18, ...'ftyp$brand'.codeUnits, 0, 0, 0, 0];

      expect(sniff([0xff, 0xd8, 0xff, 0xe1]), 'image/jpeg');
      expect(sniff([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a]), 'image/png');
      expect(sniff('GIF89a'.codeUnits), 'image/gif');
      expect(sniff([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]), 'image/webp');
      expect(sniff([0x1a, 0x45, 0xdf, 0xa3, 0x9f]), 'video/webm');
      expect(sniff(iso('isom')), 'video/mp4');
      expect(sniff(iso('qt  ')), 'video/quicktime');
      expect(sniff(iso('heic')), 'image/heic');
      expect(sniff([1, 2]), isNull);
    });
  });

  group('PickedMedia', () {
    test('tells photos from videos', () {
      final photo = PickedMedia(bytes: _bytes([1]), name: 'a.jpg', mimeType: 'image/jpeg');
      final video = PickedMedia(bytes: _bytes([1]), name: 'a.mp4', mimeType: 'video/mp4');
      expect((photo.isImage, photo.isVideo), (true, false));
      expect((video.isImage, video.isVideo), (false, true));
    });
  });

  group('PlatformMediaPicker', () {
    test('picks a gallery photo exactly as stored: no resizing, metadata kept', () async {
      // An XFile outside the web takes its name from the path, split on the
      // host's separator, so the path is written in the host's separators.
      final stored = p.join(p.separator, 'tmp', 'IMG_0042.JPG');
      final images = _FakeImagePicker(XFile.fromData(_bytes([0xff, 0xd8, 0xff, 0xe1, 1]), name: 'IMG_0042.JPG', path: stored));
      final picked = (await PlatformMediaPicker(images: images).pickPhoto())!;

      expect(images.calls, ['image gallery null null null true rear']);
      expect(picked.bytes, [0xff, 0xd8, 0xff, 0xe1, 1]);
      expect(picked.name, 'IMG_0042.JPG');
      expect(picked.mimeType, 'image/jpeg');
      expect(picked.path, stored);
    });

    test('takes a photo with the back camera', () async {
      final images = _FakeImagePicker(XFile.fromData(_bytes([0xff, 0xd8, 0xff]), name: 'photo.jpg'));
      await PlatformMediaPicker(images: images).takePhoto();
      expect(images.calls, ['image camera null null null true rear']);
    });

    test('picks a gallery video', () async {
      final images = _FakeImagePicker(XFile.fromData(_bytes([0, 0, 0, 0x18, ...'ftypqt  '.codeUnits]), name: 'IMG_0043.MOV'));
      final picked = (await PlatformMediaPicker(images: images).pickVideo())!;

      expect(images.calls, ['video gallery null']);
      expect(picked.mimeType, 'video/quicktime');
      expect(picked.isVideo, isTrue);
    });

    test('turns away a gallery video over the size asked for, before reading it', () async {
      final images = _FakeImagePicker(XFile.fromData(Uint8List(11), name: 'IMG_0044.MOV'));
      await expectLater(
        PlatformMediaPicker(images: images).pickVideo(maxBytes: 10),
        throwsA(isA<PickedTooLarge>().having((e) => (e.bytes, e.maxBytes), 'size', (11, 10))),
      );
      expect((await PlatformMediaPicker(images: images).pickVideo(maxBytes: 11))!.bytes, hasLength(11));
    });

    test('resolves to null when the traveller cancels', () async {
      expect(await PlatformMediaPicker(images: _FakeImagePicker(null)).pickPhoto(), isNull);
    });
  });

  group('FakeMediaPicker', () {
    test('hands out queued files in turn, then cancels', () async {
      final picker = FakeMediaPicker()
        ..queueFile('trip.json', '{}'.codeUnits)
        ..queue(null);

      final file = await picker.pickFile(extensions: ['json']);
      expect(file?.mimeType, 'application/json');
      expect(await picker.pickPhoto(), isNull);
      expect(await picker.pickVideo(), isNull);
      expect(picker.calls, ['pickFile', 'pickPhoto', 'pickVideo']);
      expect(picker.extensions, [
        ['json'],
      ]);
    });
  });
}
