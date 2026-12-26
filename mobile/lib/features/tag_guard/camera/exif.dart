/// Reads the little a picked photo's EXIF says about where it came from:
/// when it was taken and on what camera. Only JPEG, and only the few tags
/// needed, so it needs no library, and it reads exactly what the Capacitor
/// app read. Every read is bounds-checked: a damaged or hostile file gives
/// an empty result, never an exception.
library;

import 'dart:convert';
import 'dart:typed_data';

class ExifInfo {
  const ExifInfo({this.takenAt, this.camera});

  /// `YYYY-MM-DDTHH:MM:SS`, plus `+02:00` when the file records its offset.
  final String? takenAt;

  /// Make and model, e.g. "Apple iPhone 15".
  final String? camera;

  @override
  bool operator ==(Object other) => other is ExifInfo && other.takenAt == takenAt && other.camera == camera;

  @override
  int get hashCode => Object.hash(takenAt, camera);

  @override
  String toString() => 'ExifInfo(takenAt: $takenAt, camera: $camera)';
}

abstract final class _Tag {
  static const make = 0x010f;
  static const model = 0x0110;
  static const dateTime = 0x0132;
  static const exifIfd = 0x8769;
  static const dateTimeOriginal = 0x9003;
  static const offsetTime = 0x9010;
  static const offsetTimeOriginal = 0x9011;
}

const _typeAscii = 2;
const _typeLong = 4;
const _typeIfd = 13;

/// "Exif\0\0", which opens the APP1 segment that holds the TIFF block.
const _exifHeader = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00];

/// The TIFF block inside the JPEG's Exif APP1 segment, or null when there is none.
Uint8List? _findTiff(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) return null;
  var pos = 2;
  while (pos + 4 <= bytes.length) {
    if (bytes[pos] != 0xff) return null;
    final marker = bytes[pos + 1];
    // Fill byte before a marker.
    if (marker == 0xff) {
      pos += 1;
      continue;
    }
    // End of image, or start of the image data: EXIF only comes before it.
    if (marker == 0xd9 || marker == 0xda) return null;
    // Markers without a length.
    if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      pos += 2;
      continue;
    }
    final length = (bytes[pos + 2] << 8) | bytes[pos + 3];
    final end = pos + 2 + length;
    if (length < 2 || end > bytes.length) return null;
    final start = pos + 4;
    if (marker == 0xe1 && end - start > _exifHeader.length && _hasExifHeader(bytes, start)) {
      return Uint8List.sublistView(bytes, start + _exifHeader.length, end);
    }
    pos = end;
  }
  return null;
}

bool _hasExifHeader(Uint8List bytes, int start) {
  for (var i = 0; i < _exifHeader.length; i++) {
    if (bytes[start + i] != _exifHeader[i]) return false;
  }
  return true;
}

class _Entry {
  const _Entry(this.type, this.count, this.valueAt);

  final int type;
  final int count;

  /// Where the entry's 4-byte value (or offset to it) sits in the TIFF block.
  final int valueAt;
}

class _Tiff {
  _Tiff(this.bytes, this.littleEndian) : _view = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final bool littleEndian;
  final ByteData _view;

  Endian get _endian => littleEndian ? Endian.little : Endian.big;

  int? u16(int at) => at >= 0 && at + 2 <= bytes.length ? _view.getUint16(at, _endian) : null;

  int? u32(int at) => at >= 0 && at + 4 <= bytes.length ? _view.getUint32(at, _endian) : null;

  Map<int, _Entry> readIfd(int? offset) {
    final entries = <int, _Entry>{};
    final count = offset == null ? null : u16(offset);
    if (offset == null || count == null) return entries;
    final fits = (bytes.length - offset - 2) ~/ 12;
    for (var i = 0; i < count && i < fits; i++) {
      final at = offset + 2 + i * 12;
      entries[u16(at)!] = _Entry(u16(at + 2)!, u32(at + 4)!, at + 8);
    }
    return entries;
  }

  String? text(_Entry? entry) {
    if (entry == null || entry.type != _typeAscii || entry.count == 0) return null;
    final start = entry.count <= 4 ? entry.valueAt : u32(entry.valueAt);
    if (start == null || start + entry.count > bytes.length) return null;
    final raw = Uint8List.sublistView(bytes, start, start + entry.count);
    final nul = raw.indexOf(0);
    final value = utf8.decode(nul == -1 ? raw : Uint8List.sublistView(raw, 0, nul), allowMalformed: true).replaceAll('\u0000', '').trim();
    return value.isEmpty ? null : value;
  }

  int? pointer(_Entry? entry) =>
      entry != null && (entry.type == _typeLong || entry.type == _typeIfd) && entry.count == 1 ? u32(entry.valueAt) : null;
}

ExifInfo _readTiff(Uint8List bytes) {
  if (bytes.length < 8) return const ExifInfo();
  final littleEndian = bytes[0] == 0x49 && bytes[1] == 0x49;
  if (!littleEndian && !(bytes[0] == 0x4d && bytes[1] == 0x4d)) return const ExifInfo();
  final tiff = _Tiff(bytes, littleEndian);
  if (tiff.u16(2) != 42) return const ExifInfo();

  final ifd0 = tiff.readIfd(tiff.u32(4));
  final exif = tiff.readIfd(tiff.pointer(ifd0[_Tag.exifIfd]));

  final takenAt =
      _toIso(tiff.text(exif[_Tag.dateTimeOriginal]), tiff.text(exif[_Tag.offsetTimeOriginal])) ??
      _toIso(tiff.text(ifd0[_Tag.dateTime]), tiff.text(exif[_Tag.offsetTime]));
  final camera = _joinCamera(tiff.text(ifd0[_Tag.make]), tiff.text(ifd0[_Tag.model]));
  return ExifInfo(takenAt: takenAt, camera: camera);
}

final _exifDate = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})');
final _offset = RegExp(r'^[+-]\d{2}:\d{2}$');

/// `2026:10:13 07:58:12` and `+02:00` → `2026-10-13T07:58:12+02:00`. Blank or impossible dates give null.
String? _toIso(String? date, String? offset) {
  final match = date == null ? null : _exifDate.firstMatch(date);
  if (match == null) return null;
  final [y, mo, d, h, mi, s] = [for (var i = 1; i <= 6; i++) match.group(i)!];
  final (year, month, day, hour, minute, second) = (int.parse(y), int.parse(mo), int.parse(d), int.parse(h), int.parse(mi), int.parse(s));
  if (year == 0 || month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 60) return null;
  return '$y-$mo-${d}T$h:$mi:$s${offset != null && _offset.hasMatch(offset) ? offset : ''}';
}

/// "Apple" + "iPhone 15" → "Apple iPhone 15", but "Canon" + "Canon EOS R6" → "Canon EOS R6".
String? _joinCamera(String? make, String? model) {
  if (make == null || model == null) return make ?? model;
  final brand = make.split(RegExp(r'\s+')).first.toLowerCase();
  return model.toLowerCase().startsWith(brand) ? model : '$make $model';
}

/// When and on what camera a JPEG was taken, from its EXIF. Anything unreadable gives an empty [ExifInfo].
ExifInfo readExif(Uint8List bytes) {
  try {
    final tiff = _findTiff(bytes);
    return tiff == null ? const ExifInfo() : _readTiff(tiff);
  } on Object {
    return const ExifInfo();
  }
}
