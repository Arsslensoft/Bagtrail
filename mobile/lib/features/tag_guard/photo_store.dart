import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/blob_store.dart';

/// Tag guard's photos: one JPEG each in the `tag-guard` folder, `<id>.jpg`.
class GuardPhotoStore {
  const GuardPhotoStore(this._blobs);

  final BlobStore _blobs;

  Future<void> savePhoto(String id, Uint8List bytes) => _blobs.save(id, bytes);

  /// The photo's JPEG bytes, or null when it is gone.
  Future<Uint8List?> loadPhoto(String id) => _blobs.load(id);

  /// The photo as a data URL, for embedding in a self-contained report, or null when it is gone.
  Future<String?> loadPhotoDataUrl(String id) async {
    final bytes = await loadPhoto(id);
    return bytes == null ? null : 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }

  /// Deletes the photos, skipping any already gone.
  Future<void> deletePhotos(Iterable<String> ids) => _blobs.delete(ids);

  /// Ids of every photo in the store.
  Future<List<String>> listPhotoIds() => _blobs.listIds();

  /// Deletes every photo, with the folder that held them.
  Future<void> deleteAllPhotos() => _blobs.deleteAll();
}

final guardPhotoStoreProvider = Provider<GuardPhotoStore>((ref) => GuardPhotoStore(ref.watch(appStorageProvider).guardPhotos));

/// A photo's bytes, for showing it; null when it is gone.
final guardPhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>(
  (ref, photoId) => ref.watch(guardPhotoStoreProvider).loadPhoto(photoId),
);
