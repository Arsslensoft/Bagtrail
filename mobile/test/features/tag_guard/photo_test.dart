import 'dart:typed_data';

import 'package:bagtrail/features/tag_guard/photo.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('preparePhoto', () {
    test('scales a large photo down to 1600 pixels on its long edge and fingerprints the kept JPEG', () async {
      final big = img.encodeJpg(img.Image(width: 3200, height: 1000));

      final prepared = await preparePhoto(big);
      final kept = img.decodeJpg(prepared.bytes)!;

      expect((kept.width, kept.height), (1600, 500));
      expect((prepared.width, prepared.height), (1600, 500));
      expect(prepared.sha256, sha256.convert(prepared.bytes).toString());
      expect(prepared.dataUrl, startsWith('data:image/jpeg;base64,/9j/'));
    });

    test('keeps a small photo at its size', () {
      final prepared = prepareJpeg(img.encodeJpg(img.Image(width: 800, height: 600)));
      expect((prepared.width, prepared.height), (800, 600));
    });

    test('turns a photo upright and keeps none of its metadata', () {
      final sideways = img.Image(width: 400, height: 200);
      sideways.exif.imageIfd.orientation = 6;
      sideways.exif.imageIfd.make = 'Apple';

      final prepared = prepareJpeg(img.encodeJpg(sideways));
      final kept = img.decodeJpg(prepared.bytes)!;

      expect((kept.width, kept.height), (200, 400));
      expect(kept.exif.isEmpty, isTrue);
    });

    test("says when a file isn't a photo", () {
      expect(() => prepareJpeg(Uint8List.fromList([1, 2, 3])), throwsA(isA<PhotoError>()));
    });
  });
}
