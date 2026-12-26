import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:image/image.dart' as img;

/// Long edge of a stored photo: enough to read a tag number, small enough to send.
const _maxEdge = 1600;
const _jpegQuality = 82;

/// Thrown when a picked photo can't be read.
class PhotoError implements Exception {
  const PhotoError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A photo as it will be kept: JPEG bytes and their fingerprint.
class PreparedPhoto {
  const PreparedPhoto({required this.bytes, required this.sha256, required this.width, required this.height});

  final Uint8List bytes;

  /// SHA-256 of [bytes], lower-case hex.
  final String sha256;
  final int width;
  final int height;

  String get dataUrl => 'data:image/jpeg;base64,${base64Encode(bytes)}';
}

/// Scales a photo down to at most 1600 pixels on its long edge, turns it
/// upright, re-encodes it as JPEG and fingerprints the bytes that will be
/// kept. The re-encoded file carries no metadata, as the canvas the
/// Capacitor app drew on did not. Runs on a background isolate, so the UI
/// keeps drawing while a 12-megapixel photo is decoded.
///
/// Throws [PhotoError] when [bytes] are not an image.
Future<PreparedPhoto> preparePhoto(Uint8List bytes) => Isolate.run(() => prepareJpeg(bytes));

/// [preparePhoto]'s work, on the calling isolate.
PreparedPhoto prepareJpeg(Uint8List bytes) {
  final decoded = _decode(bytes);
  if (decoded == null) throw const PhotoError("That photo couldn't be opened. Try taking it again.");
  var image = img.bakeOrientation(decoded);
  final scale = math.min(1, _maxEdge / math.max(image.width, image.height));
  if (scale < 1) {
    image = img.copyResize(
      image,
      width: (image.width * scale).round(),
      height: (image.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }
  image.exif = img.ExifData();
  final jpeg = img.encodeJpg(image, quality: _jpegQuality);
  return PreparedPhoto(bytes: jpeg, sha256: crypto.sha256.convert(jpeg).toString(), width: image.width, height: image.height);
}

img.Image? _decode(Uint8List bytes) {
  try {
    return img.decodeImage(bytes);
  } on Object {
    return null;
  }
}
