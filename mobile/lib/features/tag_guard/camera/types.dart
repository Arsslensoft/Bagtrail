import 'dart:typed_data';

import '../models.dart' show MediaSource;

export '../models.dart' show MediaSource;

enum MediaKind { photo, video }

/// A photo or video as captured, with the fingerprint of exactly the bytes that will be kept.
class CapturedMedia {
  const CapturedMedia({
    required this.kind,
    required this.bytes,
    required this.mimeType,
    required this.sha256,
    required this.takenAt,
    required this.source,
    this.width,
    this.height,
    this.durationS,
    this.originalSha256,
    this.exifTakenAt,
    this.exifCamera,
  });

  final MediaKind kind;
  final Uint8List bytes;

  /// `image/jpeg` for photos; `video/mp4` or `video/quicktime` for videos (what the phone records).
  final String mimeType;

  /// SHA-256 of [bytes], lower-case hex.
  final String sha256;

  /// Device clock when the shutter was pressed (or recording started), ISO.
  final String takenAt;
  final MediaSource source;
  final int? width;
  final int? height;

  /// Videos: length in seconds, one decimal.
  final double? durationS;

  /// Picked files only: SHA-256 of the file exactly as picked, before any resizing.
  final String? originalSha256;

  /// Picked files only: EXIF DateTimeOriginal, as `YYYY-MM-DDTHH:MM:SS` plus the EXIF offset (`+02:00`) when the file has one.
  final String? exifTakenAt;

  /// Picked files only: camera make and model from EXIF, e.g. "Apple iPhone 15".
  final String? exifCamera;

  bool get isPhoto => kind == MediaKind.photo;
  bool get isVideo => kind == MediaKind.video;

  CapturedMedia copyWith({
    MediaKind? kind,
    Uint8List? bytes,
    String? mimeType,
    String? sha256,
    String? takenAt,
    MediaSource? source,
    int? width,
    int? height,
    double? durationS,
    String? originalSha256,
    String? exifTakenAt,
    String? exifCamera,
  }) => CapturedMedia(
    kind: kind ?? this.kind,
    bytes: bytes ?? this.bytes,
    mimeType: mimeType ?? this.mimeType,
    sha256: sha256 ?? this.sha256,
    takenAt: takenAt ?? this.takenAt,
    source: source ?? this.source,
    width: width ?? this.width,
    height: height ?? this.height,
    durationS: durationS ?? this.durationS,
    originalSha256: originalSha256 ?? this.originalSha256,
    exifTakenAt: exifTakenAt ?? this.exifTakenAt,
    exifCamera: exifCamera ?? this.exifCamera,
  );

  @override
  String toString() => 'CapturedMedia(${kind.name}, ${source.name}, $mimeType, ${bytes.length} bytes, $sha256, $takenAt)';
}
