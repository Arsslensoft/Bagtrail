import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../core/storage/blob_store.dart';
import '../models/luggage.dart';

/// Photos of packed items, taken with snap to add or for a claim:
/// `Product.photoId` points here. Null while loading, null when it is gone.
final itemPhotoProvider = FutureProvider.family<Uint8List?, String>((ref, id) => ref.watch(appStorageProvider).itemPhotos.load(id));

/// Deletes photos no item points to any more: items removed, bags or trips
/// deleted. Run once at start-up, before anything can be undone, so no photo
/// an undo would bring back is lost, and only with [luggages] read whole
/// (`TripsRepository.readableLuggages`): bags that failed to read would
/// leave every photo looking unused. Returns how many went.
Future<int> sweepItemPhotos(BlobStore photos, Iterable<Luggage> luggages) async {
  final referenced = {
    for (final luggage in luggages)
      for (final product in luggage.products) ?product.photoId,
  };
  final orphans = (await photos.listIds()).where((id) => !referenced.contains(id)).toList();
  await photos.delete(orphans);
  return orphans.length;
}
