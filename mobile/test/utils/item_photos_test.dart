import 'dart:typed_data';

import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/utils/item_photos.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

void main() {
  test('deletes only the photos no item points to', () async {
    final photos = BlobStore.memory('item-photos');
    for (final id in ['kept', 'orphan']) {
      await photos.save(id, Uint8List.fromList([1, 2, 3]));
    }
    final luggages = [
      makeLuggage(
        products: [
          makeProduct(change: (p) => p.copyWith(photoId: 'kept')),
          makeProduct(id: 'no-photo'),
        ],
      ),
    ];

    expect(await sweepItemPhotos(photos, luggages), 1);
    expect(await photos.listIds(), ['kept']);
  });
}
