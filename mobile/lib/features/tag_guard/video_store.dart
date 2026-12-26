import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/blob_store.dart';

/// `video/mp4;codecs=avc1` → `video/mp4`.
String _baseType(String mimeType) => mimeType.split(';').first.trim().toLowerCase();

/// The file extension a clip of [mimeType] is kept under. Picked iPhone
/// clips are QuickTime; everything recorded in the app is MP4, and the web
/// build recorded WebM.
String videoExtension(String mimeType) => switch (_baseType(mimeType)) {
  'video/mp4' => 'mp4',
  'video/quicktime' => 'mov',
  _ => 'webm',
};

/// A clip's [bytes] as a data URL, for embedding in a self-contained report.
/// Only a type of letters, digits and `.+-/` goes in: the type comes from the
/// record, and the URL goes into the report's markup.
String videoDataUrl(List<int> bytes, String mimeType) {
  final type = _baseType(mimeType);
  return 'data:${RegExp(r'^[a-z0-9.+\-]+/[a-z0-9.+\-]+$').hasMatch(type) ? type : 'video/mp4'};base64,${base64Encode(bytes)}';
}

/// A clip to delete: its id and type, which together name its file.
typedef VideoRef = ({String id, String mimeType});

/// Tag guard's video clips, kept outside the JSON records like its photos:
/// one file per clip in the `tag-guard-video` folder, named for its type
/// (`<id>.mp4`, `.mov` or `.webm`).
class GuardVideoStore {
  const GuardVideoStore(this._blobs);

  final BlobStore _blobs;

  Future<void> saveVideo(String id, Uint8List bytes, String mimeType) => _blobs.save(id, bytes, extension: videoExtension(mimeType));

  /// Keeps the clip recorded at [path], without holding it all in memory where the store is on disk.
  Future<void> saveVideoFile(String id, String path, String mimeType) async {
    final target = _blobs.fileFor(id, extension: videoExtension(mimeType));
    // Encrypted as a whole, so read into memory after all.
    if (target == null || _blobs.encrypts) return saveVideo(id, await File(path).readAsBytes(), mimeType);
    await target.parent.create(recursive: true);
    await File(path).copy(target.path);
  }

  /// The clip's bytes, or null when it is gone.
  Future<Uint8List?> loadVideo(String id, String mimeType) => _blobs.load(id, extension: videoExtension(mimeType));

  /// The clip's file, to play it. Null for a store in memory. Encrypted
  /// while the app lock is on, so it can't be played from there.
  File? videoFile(String id, String mimeType) => _blobs.fileFor(id, extension: videoExtension(mimeType));

  /// The clip as a data URL, for embedding in a self-contained report, or null when it is gone.
  Future<String?> loadVideoDataUrl(String id, String mimeType) async {
    final bytes = await loadVideo(id, mimeType);
    return bytes == null ? null : videoDataUrl(bytes, mimeType);
  }

  /// Deletes the clips, skipping any already gone.
  Future<void> deleteVideos(Iterable<VideoRef> videos) async {
    for (final (:id, :mimeType) in videos) {
      await _blobs.delete([id], extension: videoExtension(mimeType));
    }
  }

  /// Deletes every clip, with the folder that held them.
  Future<void> deleteAllVideos() => _blobs.deleteAll();
}

final guardVideoStoreProvider = Provider<GuardVideoStore>((ref) => GuardVideoStore(ref.watch(appStorageProvider).guardVideos));
