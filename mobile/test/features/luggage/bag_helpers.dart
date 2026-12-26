import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/luggage/product_item.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/utils/product_lookup.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

/// Storage in memory holding [trips] and [luggages], as `seedAppData` did.
AppStorage seedBags({List<Trip> trips = const [], List<Luggage> luggages = const []}) => memoryStorage({
  StorageKeys.trips: jsonEncode([for (final trip in trips) trip.toJson()]),
  StorageKeys.luggages: jsonEncode([for (final luggage in luggages) luggage.toJson()]),
});

/// The Nutella barcode, which the product list shipped with the app holds.
const nutella = '3017620422003';

/// A barcode the product list doesn't hold.
const unknownBarcode = '2000000000015';

/// A product list with one product, [nutella], that can be made to wait.
class FakeProductList {
  /// While set, the list waits for it before it is read.
  Completer<void>? hold;

  Override get asOverride => productListProvider.overrideWith((ref) async {
    await hold?.future;
    return ProductList(utf8.encode('$nutella|Nutella|Ferrero|400 g\n'));
  });
}

/// Item photos in memory whose saves wait for [saved], to close a sheet
/// while a photo is still being written.
class SlowPhotos extends BlobStore {
  SlowPhotos() : super.memory('item-photos');

  /// Completed to let the saves finish.
  final saved = Completer<void>();

  @override
  Future<void> save(String id, Uint8List bytes, {String? extension}) async {
    await saved.future;
    await super.save(id, bytes, extension: extension);
  }
}

/// [storage] with its item photos kept in [itemPhotos].
AppStorage withItemPhotos(AppStorage storage, BlobStore itemPhotos) => AppStorage(
  records: storage.records,
  itemPhotos: itemPhotos,
  claimPhotos: storage.claimPhotos,
  guardPhotos: storage.guardPhotos,
  guardVideos: storage.guardVideos,
  cacheDir: storage.cacheDir,
  lockFile: storage.lockFile,
);

/// Photos picked in the camera's "Use a saved photo" are kept as they come,
/// as the Capacitor tests mocked `preparePhoto`.
Override get keepPickedPhotos => photoPreparerProvider.overrideWithValue((bytes) async => bytes);

/// Remembers what went to the share sheet instead of opening it.
class FakeSharer implements FileSharer {
  final List<(ShareableFile, ShareCopy)> shared = [];

  Override get asOverride => fileSharerProvider.overrideWithValue(this);

  @override
  Future<ShareResult> shareFile(ShareableFile file, ShareCopy copy, {Rect? origin}) async {
    shared.add((file, copy));
    return ShareResult.shared;
  }

  @override
  Future<ShareResult> saveJsonFile(String fileName, String json, ShareCopy copy, {Rect? origin}) => shareFile(
    ShareableFile.text(fileName: fileName, mimeType: 'application/json', text: json, folder: 'exports'),
    copy,
    origin: origin,
  );
}

/// The bag as stored now.
Luggage storedBag(ProviderContainer container, [String id = 'bag-1']) => container.read(tripsRepositoryProvider).luggageById(id)!;

/// The items of the bag as stored now.
List<Product> storedProducts(ProviderContainer container, [String id = 'bag-1']) => storedBag(container, id).products;

/// The row of the bag's list showing [name].
Finder productRow(String name) => find.ancestor(of: find.text(name), matching: find.byType(ProductItem)).first;

/// [finder] inside the row showing [name].
Finder inRow(String name, Finder finder) => find.descendant(of: productRow(name), matching: finder);

/// A phone-wide screen tall enough that a whole bag page is built at once,
/// as a browser renders the whole page, so a count at the top can be
/// checked after tapping an item further down.
void useTallScreen(WidgetTester tester, {Size size = const Size(420, 2400)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Takes the app off screen and lets the providers it watched go, for a
/// test that pumped the app a second time, as a page reload: the first
/// app's providers are let go on a timer that would otherwise still be
/// pending when the test ends.
Future<void> settleUnmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}
