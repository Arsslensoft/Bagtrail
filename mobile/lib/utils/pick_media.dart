import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

/// A photo, video or file the traveller chose on the phone, read into memory.
class PickedMedia {
  const PickedMedia({required this.bytes, required this.name, required this.mimeType, this.path});

  final Uint8List bytes;

  /// The file's name as the phone gave it, like `IMG_0042.jpg`.
  final String name;

  /// From the picker when it says, otherwise from the name or the first
  /// bytes; `application/octet-stream` when none of them tell.
  final String mimeType;

  /// Where the picker left a copy, when it did.
  final String? path;

  bool get isVideo => mimeType.startsWith('video/');
  bool get isImage => mimeType.startsWith('image/');
}

/// Thrown by a pick, before the file is read into memory, when it is larger
/// than the caller can take.
class PickedTooLarge implements Exception {
  const PickedTooLarge({required this.bytes, required this.maxBytes});

  final int bytes;
  final int maxBytes;

  @override
  String toString() => 'PickedTooLarge($bytes bytes, at most $maxBytes)';
}

/// Picks photos, videos and files from the phone, for the "pick from the
/// phone" paths: a saved photo or clip for tag guard, a photo for snap to
/// add, a trip file to import. Each resolves to null when the traveller
/// cancels.
abstract interface class MediaPicker {
  /// Takes a photo with the phone's own camera app, like an `<input capture>`.
  Future<PickedMedia?> takePhoto();

  /// A photo from the gallery, exactly as stored: no resizing, so its EXIF
  /// and its fingerprint are those of the original.
  Future<PickedMedia?> pickPhoto();

  /// A video from the gallery, exactly as stored. One over [maxBytes] throws
  /// [PickedTooLarge] before it is read.
  Future<PickedMedia?> pickVideo({int? maxBytes});

  /// Any file from the Files app, limited to [extensions] (without dots) when given.
  Future<PickedMedia?> pickFile({List<String>? extensions});
}

/// The phone's pickers. Tests override this with `FakeMediaPicker`
/// (`test/fakes/fake_media_picker.dart`).
final mediaPickerProvider = Provider<MediaPicker>((ref) => PlatformMediaPicker());

/// [MediaPicker] over `image_picker` (camera and gallery) and `file_picker` (files).
class PlatformMediaPicker implements MediaPicker {
  PlatformMediaPicker({ImagePicker? images}) : _images = images ?? ImagePicker();

  final ImagePicker _images;

  @override
  Future<PickedMedia?> takePhoto() async =>
      _read(await _images.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.rear));

  @override
  Future<PickedMedia?> pickPhoto() async => _read(await _images.pickImage(source: ImageSource.gallery));

  @override
  Future<PickedMedia?> pickVideo({int? maxBytes}) async => _read(await _images.pickVideo(source: ImageSource.gallery), maxBytes: maxBytes);

  @override
  Future<PickedMedia?> pickFile({List<String>? extensions}) async {
    final file = await FilePicker.pickFile(type: extensions == null ? FileType.any : FileType.custom, allowedExtensions: extensions);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedMedia(
      bytes: bytes,
      name: file.name,
      mimeType: mimeTypeOf(file.name, bytes: bytes),
      path: file.path,
    );
  }

  Future<PickedMedia?> _read(XFile? file, {int? maxBytes}) async {
    if (file == null) return null;
    // Checked before reading: a long clip would otherwise be held in memory whole only to be turned away.
    if (maxBytes != null) {
      final length = await file.length();
      if (length > maxBytes) throw PickedTooLarge(bytes: length, maxBytes: maxBytes);
    }
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty ? file.name : p.basename(file.path);
    return PickedMedia(
      bytes: bytes,
      name: name,
      mimeType: mimeTypeOf(name, bytes: bytes, reported: file.mimeType),
      path: file.path,
    );
  }
}

const _byExtension = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'mp4': 'video/mp4',
  'm4v': 'video/x-m4v',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
  '3gp': 'video/3gpp',
  'json': 'application/json',
  'pdf': 'application/pdf',
};

/// The MIME type of a file: what the picker [reported] when it says, else
/// from the extension of [name], else from the first [bytes].
String mimeTypeOf(String name, {Uint8List? bytes, String? reported}) {
  if (reported != null && reported.contains('/')) return reported.split(';').first.trim().toLowerCase();
  final extension = p.extension(name).replaceFirst('.', '').toLowerCase();
  return _byExtension[extension] ?? (bytes == null ? null : sniffMimeType(bytes)) ?? 'application/octet-stream';
}

/// Recognises the formats a phone saves photos and clips in by their first bytes.
String? sniffMimeType(Uint8List bytes) {
  bool startsWith(List<int> prefix, [int at = 0]) {
    if (bytes.length < at + prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[at + i] != prefix[i]) return false;
    }
    return true;
  }

  if (startsWith([0xff, 0xd8, 0xff])) return 'image/jpeg';
  if (startsWith([0x89, 0x50, 0x4e, 0x47])) return 'image/png';
  if (startsWith([0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (startsWith([0x52, 0x49, 0x46, 0x46]) && startsWith([0x57, 0x45, 0x42, 0x50], 8)) return 'image/webp';
  if (startsWith([0x1a, 0x45, 0xdf, 0xa3])) return 'video/webm';
  // ISO media: `ftyp` at byte 4, then the brand.
  if (startsWith([0x66, 0x74, 0x79, 0x70], 4) && bytes.length >= 12) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    if (brand == 'qt  ') return 'video/quicktime';
    if (brand.startsWith('hei') || brand == 'mif1' || brand == 'msf1') return 'image/heic';
    return 'video/mp4';
  }
  return null;
}
