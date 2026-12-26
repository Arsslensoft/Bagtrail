import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../../../utils/pick_media.dart';
import '../hash.dart';
import '../photo.dart' as photo;
import 'exif.dart';
import 'types.dart';

/// Turns what the camera and the pickers hand over into [CapturedMedia]:
/// the bytes that will be kept, fingerprinted. The Capacitor app grabbed
/// canvas frames and joined `MediaRecorder` chunks; the `camera` plugin
/// gives a finished JPEG or clip, so this keeps those bytes as they are.
/// Fingerprints are taken with [sha256Hex], off the UI thread for anything
/// but small files, so a long clip doesn't freeze the camera.

/// The largest video that can be picked from the phone. The record goes out
/// as one file with every photo and video in it as Base64, a third larger
/// than they are, and mail and message apps only take files up to a size;
/// one recorded in the app is at most 20 seconds long.
const maxPickedVideoBytes = 20 * 1024 * 1024;

/// What the traveller is told about a video over [maxPickedVideoBytes].
const pickedVideoTooLarge = 'That video is over 20 MB. Choose a shorter one, or film it here.';

/// `video/mp4;codecs=avc1` → `video/mp4`.
String baseMimeType(String type) => type.split(';').first.trim().toLowerCase();

/// What the phone recorded a clip as, from the file it wrote: MP4 on
/// Android and recent iOS, QuickTime where iOS writes `.mov`.
String videoMimeTypeOf(String path) {
  final type = mimeTypeOf(p.basename(path));
  return type.startsWith('video/') ? type : 'video/mp4';
}

double _tenths(num seconds) => (seconds * 10).round() / 10;

/// Long edge of a photo from the in-app camera, as the Capacitor app's `captureFrame`.
const cameraPhotoMaxEdge = 1920;
const cameraPhotoQuality = 90;

/// A photo just taken with the in-app camera. The JPEG is kept exactly as
/// the camera wrote it when it is no bigger than [maxEdge] (the camera is
/// asked for 1080p, so it usually is) or its size can't be read; a bigger
/// one is scaled down and encoded once more, off the UI thread. The
/// fingerprint is of the kept bytes.
Future<CapturedMedia> mediaFromPhoto(
  Uint8List jpeg, {
  required String takenAt,
  int maxEdge = cameraPhotoMaxEdge,
  int quality = cameraPhotoQuality,
}) async {
  var bytes = jpeg;
  var size = jpegSize(jpeg);
  if (size != null && (size.$1 > maxEdge || size.$2 > maxEdge)) {
    final scaled = await Isolate.run(() => _scaleJpeg(jpeg, maxEdge, quality));
    if (scaled == null) throw const FormatException("Couldn't take the photo. Try again.");
    bytes = scaled;
    size = jpegSize(bytes);
  }
  return CapturedMedia(
    kind: MediaKind.photo,
    bytes: bytes,
    mimeType: 'image/jpeg',
    sha256: await sha256Hex(bytes),
    takenAt: takenAt,
    source: MediaSource.camera,
    width: size?.$1,
    height: size?.$2,
  );
}

Uint8List? _scaleJpeg(Uint8List jpeg, int maxEdge, int quality) {
  final decoded = img.decodeImage(jpeg);
  if (decoded == null) return null;
  final upright = img.bakeOrientation(decoded);
  final scale = maxEdge / (upright.width > upright.height ? upright.width : upright.height);
  final scaled = scale >= 1
      ? upright
      : img.copyResize(
          upright,
          width: (upright.width * scale).round(),
          height: (upright.height * scale).round(),
          interpolation: img.Interpolation.average,
        );
  return img.encodeJpg(scaled, quality: quality);
}

/// Width and height from a JPEG's frame header, without decoding it; null
/// when [bytes] isn't a JPEG or has no frame header.
(int, int)? jpegSize(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) return null;
  var pos = 2;
  while (pos + 4 <= bytes.length) {
    if (bytes[pos] != 0xff) return null;
    final marker = bytes[pos + 1];
    if (marker == 0xff) {
      pos++;
      continue;
    }
    // Markers without a length: TEM and the restart markers.
    if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd8)) {
      pos += 2;
      continue;
    }
    if (marker == 0xd9 || marker == 0xda) return null;
    final length = (bytes[pos + 2] << 8) | bytes[pos + 3];
    // Every start-of-frame marker but DHT (C4), JPG (C8) and DAC (CC).
    final frame = marker >= 0xc0 && marker <= 0xcf && marker != 0xc4 && marker != 0xc8 && marker != 0xcc;
    if (frame) {
      if (pos + 9 > bytes.length) return null;
      final height = (bytes[pos + 5] << 8) | bytes[pos + 6];
      final width = (bytes[pos + 7] << 8) | bytes[pos + 8];
      return width > 0 && height > 0 ? (width, height) : null;
    }
    pos += 2 + length;
  }
  return null;
}

/// A clip the in-app camera recorded, fingerprinted exactly as recorded.
/// [durationMs] is how long the shutter was held, rounded to a tenth of a second.
Future<CapturedMedia> mediaFromRecording(
  Uint8List bytes, {
  required String mimeType,
  required String takenAt,
  required int durationMs,
}) async => CapturedMedia(
  kind: MediaKind.video,
  bytes: bytes,
  mimeType: baseMimeType(mimeType),
  sha256: await sha256Hex(bytes),
  takenAt: takenAt,
  source: MediaSource.camera,
  durationS: _tenths(durationMs / 1000),
);

/// Scales a picked photo down and encodes it as JPEG: `photo.dart`'s
/// `preparePhoto`, which tests swap through [photoPreparerProvider].
typedef PhotoPreparer = Future<Uint8List> Function(Uint8List picked);

/// Reads a video's length in seconds, or null when it can't in time.
typedef VideoLengthReader = Future<double?> Function(PickedMedia file);

/// How [mediaFromFile] re-encodes a picked photo. Widget tests override it,
/// as the Capacitor tests mocked `preparePhoto`, since decoding a real photo
/// there is slow.
final photoPreparerProvider = Provider<PhotoPreparer>((ref) => preparePickedPhoto);

/// How [mediaFromFile] reads a picked video's length. Tests override it:
/// there is no video plugin there.
final videoLengthReaderProvider = Provider<VideoLengthReader>((ref) => readVideoLength);

/// [photo.preparePhoto]'s kept JPEG.
Future<Uint8List> preparePickedPhoto(Uint8List picked) async => (await photo.preparePhoto(picked)).bytes;

/// The length of a picked video, read by opening it in a video player for
/// at most [timeout]. Null when the phone can't say (or says it is endless).
Future<double?> readVideoLength(PickedMedia file, {Duration timeout = const Duration(seconds: 4)}) async {
  final path = file.path;
  if (path == null) return null;
  final player = VideoPlayerController.file(File(path));
  try {
    await player.initialize().timeout(timeout);
    final seconds = player.value.duration.inMilliseconds / 1000;
    return seconds > 0 && seconds.isFinite ? seconds : null;
  } catch (_) {
    return null;
  } finally {
    unawaited(player.dispose().catchError((_) {}));
  }
}

/// Deletes the copy a picker left of [file] in one of the app's own
/// [folders], its cache or temp folder, once the app has read it. The copy
/// is the photo or clip exactly as picked, unencrypted, and the record keeps
/// what it needs: the photo scaled down, or the clip, and the original's
/// fingerprint. A file anywhere else is the phone's, and is left alone.
Future<void> discardPickedCopy(PickedMedia file, Iterable<Directory> folders) async {
  final path = file.path;
  if (path == null || path.isEmpty) return;
  final absolute = p.normalize(File(path).absolute.path);
  if (!folders.any((dir) => p.isWithin(p.normalize(dir.absolute.path), absolute))) return;
  try {
    await File(absolute).delete();
  } on FileSystemException {
    // Gone already, or the picker's to tidy.
  }
}

/// A photo or video picked from the phone instead of taken in the app.
/// Keeps the hash and EXIF of the file exactly as picked; a photo is then
/// scaled down and re-encoded like any other, and its fingerprint is of the
/// kept JPEG. A video is kept exactly as it is.
Future<CapturedMedia> mediaFromFile(
  PickedMedia file, {
  required String takenAt,
  PhotoPreparer preparePhoto = preparePickedPhoto,
  ExifInfo Function(Uint8List bytes) exif = readExif,
  VideoLengthReader videoLength = readVideoLength,
}) async {
  final original = file.bytes;
  final originalSha256 = await sha256Hex(original);

  if (file.isVideo) {
    final seconds = await videoLength(file).catchError((Object _) => null);
    return CapturedMedia(
      kind: MediaKind.video,
      bytes: original,
      mimeType: baseMimeType(file.mimeType),
      sha256: originalSha256,
      takenAt: takenAt,
      source: MediaSource.file,
      durationS: seconds == null || !seconds.isFinite || seconds <= 0 ? null : _tenths(seconds),
      originalSha256: originalSha256,
    );
  }

  final info = exif(original);
  final bytes = await preparePhoto(original);
  return CapturedMedia(
    kind: MediaKind.photo,
    bytes: bytes,
    mimeType: 'image/jpeg',
    sha256: await sha256Hex(bytes),
    takenAt: takenAt,
    source: MediaSource.file,
    originalSha256: originalSha256,
    exifTakenAt: info.takenAt,
    exifCamera: info.camera,
  );
}
