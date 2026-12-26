import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/features/tag_guard/camera/exif.dart';
import 'package:flutter_test/flutter_test.dart';

const ascii = 2;
const long = 4;

/// A tag: text is written as ASCII with its NUL; a number as a LONG.
typedef Tag = ({int tag, Object value});

/// A TIFF block with IFD0 and, when given, an Exif IFD that IFD0 points to.
Uint8List tiff(bool littleEndian, List<Tag> ifd0, [List<Tag>? exif]) {
  final endian = littleEndian ? Endian.little : Endian.big;
  final ifd0Tags = exif != null ? [...ifd0, (tag: 0x8769, value: 0)] : ifd0;
  int ifdSize(List<Tag> tags) => 2 + tags.length * 12 + 4;
  const ifd0At = 8;
  final exifAt = ifd0At + ifdSize(ifd0Tags);
  var dataAt = exifAt + (exif != null ? ifdSize(exif) : 0);
  final out = Uint8List(1024);
  final view = ByteData.sublistView(out);
  out.setAll(0, littleEndian ? [0x49, 0x49] : [0x4d, 0x4d]);
  view.setUint16(2, 42, endian);
  view.setUint32(4, ifd0At, endian);

  void writeIfd(int at, List<Tag> tags) {
    view.setUint16(at, tags.length, endian);
    for (final (i, (:tag, :value)) in tags.indexed) {
      final entry = at + 2 + i * 12;
      view.setUint16(entry, tag, endian);
      if (value is int) {
        view.setUint16(entry + 2, long, endian);
        view.setUint32(entry + 4, 1, endian);
        view.setUint32(entry + 8, tag == 0x8769 ? exifAt : value, endian);
        continue;
      }
      final text = utf8.encode('$value\u0000');
      view.setUint16(entry + 2, ascii, endian);
      view.setUint32(entry + 4, text.length, endian);
      if (text.length <= 4) {
        out.setAll(entry + 8, text);
      } else {
        view.setUint32(entry + 8, dataAt, endian);
        out.setAll(dataAt, text);
        dataAt += text.length;
      }
    }
    view.setUint32(at + 2 + tags.length * 12, 0, endian);
  }

  writeIfd(ifd0At, ifd0Tags);
  if (exif != null) writeIfd(exifAt, exif);
  return Uint8List.fromList(out.sublist(0, dataAt));
}

/// A JPEG: SOI, a JFIF APP0, the Exif APP1, then a stub of image data.
Uint8List jpeg(Uint8List block) {
  final app1Length = 2 + 6 + block.length;
  return Uint8List.fromList([
    0xff, 0xd8, //
    0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    0xff, 0xe1, app1Length >> 8, app1Length & 0xff, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00,
    ...block,
    0xff, 0xda, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3f, 0x00, 0x12, 0x34,
    0xff, 0xd9,
  ]);
}

Uint8List iphone(bool littleEndian) => jpeg(
  tiff(
    littleEndian,
    [(tag: 0x010f, value: 'Apple'), (tag: 0x0110, value: 'iPhone 15'), (tag: 0x0132, value: '2026:10:13 09:30:00')],
    [(tag: 0x9003, value: '2026:10:13 07:58:12'), (tag: 0x9011, value: '+02:00')],
  ),
);

void main() {
  group('readExif', () {
    test('reads when and on what camera a photo was taken, in either byte order', () {
      const expected = ExifInfo(takenAt: '2026-10-13T07:58:12+02:00', camera: 'Apple iPhone 15');
      expect(readExif(iphone(true)), expected);
      expect(readExif(iphone(false)), expected);
    });

    test('leaves the time without an offset when the file has none', () {
      final photo = jpeg(tiff(false, [(tag: 0x010f, value: 'Canon')], [(tag: 0x9003, value: '2025:06:14 18:05:59')]));
      expect(readExif(photo), const ExifInfo(takenAt: '2025-06-14T18:05:59', camera: 'Canon'));
    });

    test('does not repeat the make when the model already names it', () {
      String? camera(String make, String model) =>
          readExif(jpeg(tiff(true, [(tag: 0x010f, value: make), (tag: 0x0110, value: model)]))).camera;
      expect(camera('Canon', 'Canon EOS R6'), 'Canon EOS R6');
      expect(camera('NIKON CORPORATION', 'NIKON D750'), 'NIKON D750');
      expect(camera('Google', 'Pixel 8'), 'Google Pixel 8');
      // Short values sit inside the entry itself; padding is trimmed.
      expect(camera('LG', 'G8  '), 'LG G8');
      expect(camera('SAMSUNG   ', 'SM-S911B'), 'SAMSUNG SM-S911B');
    });

    test('falls back to the date the file was written, with its own offset', () {
      final noOriginal = jpeg(tiff(true, [(tag: 0x0132, value: '2026:10:13 09:30:00')]));
      expect(readExif(noOriginal), const ExifInfo(takenAt: '2026-10-13T09:30:00'));

      final withOffset = jpeg(tiff(true, [(tag: 0x0132, value: '2026:10:13 09:30:00')], [(tag: 0x9010, value: '-05:00')]));
      expect(readExif(withOffset), const ExifInfo(takenAt: '2026-10-13T09:30:00-05:00'));
    });

    test('ignores blank dates and offsets', () {
      final blank = jpeg(tiff(true, [], [(tag: 0x9003, value: '0000:00:00 00:00:00'), (tag: 0x9011, value: '   :  ')]));
      expect(readExif(blank), const ExifInfo());

      final noOffset = jpeg(tiff(true, [], [(tag: 0x9003, value: '2026:10:13 07:58:12'), (tag: 0x9011, value: '   :  ')]));
      expect(readExif(noOffset), const ExifInfo(takenAt: '2026-10-13T07:58:12'));
    });

    test('keeps what it can read when an offset points outside the file', () {
      final block = tiff(true, [(tag: 0x010f, value: 'Apple')], [(tag: 0x9003, value: '2026:10:13 07:58:12')]);
      // IFD0's second entry is the Exif pointer; send it past the end.
      ByteData.sublistView(block).setUint32(8 + 2 + 12 + 8, 0xfffffff0, Endian.little);
      expect(readExif(jpeg(block)), const ExifInfo(camera: 'Apple'));
    });

    test('gives nothing for garbage, truncated, empty or non-JPEG input', () {
      expect(readExif(Uint8List(0)), const ExifInfo());
      expect(readExif(Uint8List.fromList([0xff, 0xd8])), const ExifInfo());
      expect(readExif(utf8.encode('not a photo at all')), const ExifInfo());
      expect(readExif(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13])), const ExifInfo());

      var seed = 7;
      final noise = Uint8List.fromList([for (var i = 0; i < 4096; i++) (seed = (seed * 1103515245 + 12345) % 2147483648) & 0xff]);
      noise.setAll(0, [0xff, 0xd8]);
      expect(readExif(noise), const ExifInfo());

      // Cut anywhere before the end of the Exif segment: nothing, and never an exception.
      final whole = iphone(true);
      // The APP1 marker follows SOI and the 18-byte APP0; its length counts from byte 22.
      final exifEnd = 22 + ((whole[22] << 8) | whole[23]);
      for (var length = 0; length < exifEnd; length++) {
        expect(readExif(Uint8List.sublistView(whole, 0, length)), const ExifInfo(), reason: 'cut at $length');
      }
      expect(
        readExif(Uint8List.sublistView(whole, 0, exifEnd)),
        const ExifInfo(takenAt: '2026-10-13T07:58:12+02:00', camera: 'Apple iPhone 15'),
      );
    });

    test('skips segments before the Exif one, including an XMP APP1', () {
      final photo = iphone(true);
      final xmp = utf8.encode('http://ns.adobe.com/xap/1.0/\u0000<x/>');
      final segment = [0xff, 0xe1, 0, xmp.length + 2, ...xmp];
      final withXmp = Uint8List.fromList([...photo.sublist(0, 2), ...segment, ...photo.sublist(2)]);
      expect(readExif(withXmp).camera, 'Apple iPhone 15');
    });
  });
}
