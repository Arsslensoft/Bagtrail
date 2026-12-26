import 'dart:async';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/features/luggage/item_details_sheet.dart';
import 'package:bagtrail/features/luggage/product_credit.dart';
import 'package:bagtrail/features/tag_guard/camera/camera_capture.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_camera.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'bag_helpers.dart';

const _bagUrl = '/trips/trip-1/luggage/bag-1';

void main() {
  late FakeCamera camera;

  setUp(() => camera = FakeCamera());

  Future<(ProviderContainer, AppStorage)> open(
    WidgetTester tester, {
    Product? product,
    Future<void> Function(AppStorage)? before,
    BlobStore? itemPhotos,
  }) async {
    useTallScreen(tester);
    final seeded = seedBags(
      trips: [makeTrip(id: 'trip-1')],
      luggages: [
        makeLuggage(
          id: 'bag-1',
          products: [product ?? makeProduct(id: 'cam', barcode: '4549292157246', name: 'Camera')],
        ),
      ],
    );
    final storage = itemPhotos == null ? seeded : withItemPhotos(seeded, itemPhotos);
    await before?.call(storage);
    final (container, _) = await pumpApp(
      tester,
      location: _bagUrl,
      storage: storage,
      overrides: [
        ...FakeScanner().overrides,
        camera.asOverride,
        photoPreparerProvider.overrideWithValue((bytes) async => bytes),
        videoLengthReaderProvider.overrideWithValue((_) async => null),
      ],
    );
    await tester.pumpAndSettle();
    return (container, storage);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final field = find.widgetWithText(TextField, label);
    await Scrollable.ensureVisible(tester.element(field), alignment: 0.5);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  Future<void> openDetails(WidgetTester tester, String name) => tap(tester, find.bySemanticsLabel('Details of $name'));

  Product saved(ProviderContainer container) => storedProducts(container).first;

  group('item details', () {
    testWidgets('records what an item cost, when it was bought and what it weighs', (tester) async {
      final (container, _) = await open(tester);

      await openDetails(tester, 'Camera');
      expect(find.text('4549292157246'), findsOneWidget);
      await type(tester, 'Value of one', '649,90');
      await tap(tester, find.byType(DropdownButtonFormField<String>));
      await tap(tester, find.text('EUR').last);
      await tap(tester, find.widgetWithText(TextField, 'Bought on'));
      await tap(tester, find.byTooltip('Switch to input'));
      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), '06/14/2025');
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('Bought on this trip'));
      await type(tester, 'Weight of one', '710');
      await tap(tester, find.text('Done'));

      final product = saved(container);
      expect(product.value, 649.9);
      expect(product.currency, 'EUR');
      expect(product.purchasedAt, '2025-06-14');
      expect(product.boughtOnTrip, isTrue);
      expect(product.weightGrams, 710);
      expect(find.text('4549292157246 · €649.90'), findsOneWidget);
    });

    testWidgets('offers the volume field for liquids, with the pack size as a hint', (tester) async {
      final (container, _) = await open(
        tester,
        product: makeProduct(
          id: 'sh',
          name: 'Shampoo',
          change: (p) => p.copyWith(netContent: '250 ml'),
        ),
      );

      await openDetails(tester, 'Shampoo');

      expect(find.text('250 ml from the pack size.'), findsOneWidget);
      expect(find.text('About 295 g if left empty, from the pack size.'), findsOneWidget);
      await type(tester, 'Volume', '100');
      await tap(tester, find.text('Done'));
      expect(saved(container).volumeMl, 100);
    });

    testWidgets('will not close on an amount it cannot read', (tester) async {
      final (container, _) = await open(tester);

      await openDetails(tester, 'Camera');
      await type(tester, 'Value of one', 'lots');
      await tap(tester, find.text('Done'));

      expect(find.text('Enter an amount, for example 49.90.'), findsOneWidget);
      expect(saved(container).value, isNull);
    });

    testWidgets("asks again for an amount that could be a thousand or a little over one, and reads it in the item's currency", (
      tester,
    ) async {
      final (container, _) = await open(tester);

      await openDetails(tester, 'Camera');
      await tap(tester, find.byType(DropdownButtonFormField<String>));
      await tap(tester, find.text('EUR').last);
      await type(tester, 'Value of one', '1,240');
      await tap(tester, find.text('Done'));
      expect(find.text('Enter an amount, for example 49.90.'), findsOneWidget);
      expect(saved(container).value, isNull);

      await type(tester, 'Value of one', '1.240,50');
      await tap(tester, find.text('Done'));
      expect(saved(container).value, 1240.5);
    });

    testWidgets('keeps the valid fields when left by going back', (tester) async {
      final (container, _) = await open(tester);

      await openDetails(tester, 'Camera');
      await type(tester, 'Value of one', 'lots');
      await type(tester, 'Weight of one', '350');
      await tap(tester, find.byTooltip('Go back'));

      expect(saved(container).value, isNull);
      expect(saved(container).weightGrams, 350);
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('keeps a photo of the item, and deletes the old one when it is replaced', (tester) async {
      final (container, storage) = await open(
        tester,
        product: makeProduct(
          id: 'cam',
          name: 'Camera',
          change: (p) => p.copyWith(photoId: 'old'),
        ),
        before: (storage) => storage.itemPhotos.save('old', fakePhotoBytes.sublist(0, 4)),
      );

      await openDetails(tester, 'Camera');
      expect(find.bySemanticsLabel('Photo of Camera'), findsOneWidget);

      await tap(tester, find.text('Replace photo'));
      await emitCapture(tester);
      await tester.pumpAndSettle();

      final photoId = saved(container).photoId;
      expect(photoId, isNot('old'));
      expect(photoId, isNotNull);
      expect(await storage.itemPhotos.load(photoId!), fakePhotoBytes);
      expect(await storage.itemPhotos.load('old'), isNull);
      expect(find.bySemanticsLabel('Photo of Camera'), findsOneWidget);
    });

    testWidgets('keeps a photo that was still saving when the sheet was closed', (tester) async {
      final photos = SlowPhotos();
      final (container, storage) = await open(tester, itemPhotos: photos);
      await openDetails(tester, 'Camera');
      await tap(tester, find.text('Add photo'));

      // Handed over without waiting: the camera waits for the photo to be kept.
      final camera = tester.state<CameraCaptureViewState>(find.byType(CameraCaptureView).last);
      unawaited(
        camera.deliverForTest(
          CapturedMedia(
            kind: MediaKind.photo,
            bytes: fakePhotoBytes,
            mimeType: 'image/jpeg',
            sha256: '',
            takenAt: '2026-10-15T08:00:00Z',
            source: MediaSource.camera,
          ),
        ),
      );
      await tester.pump();
      Navigator.of(tester.element(find.byType(ItemDetailsSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ItemDetailsSheet), findsNothing);
      photos.saved.complete();
      await tester.pumpAndSettle();

      final photoId = saved(container).photoId;
      expect(photoId, isNotNull);
      expect(await storage.itemPhotos.load(photoId!), fakePhotoBytes);
    });

    testWidgets('removes a photo', (tester) async {
      final (container, storage) = await open(
        tester,
        product: makeProduct(
          id: 'cam',
          name: 'Camera',
          change: (p) => p.copyWith(photoId: 'old'),
        ),
        before: (storage) => storage.itemPhotos.save('old', fakePhotoBytes),
      );

      await openDetails(tester, 'Camera');
      await tap(tester, find.text('Remove'));

      expect(saved(container).photoId, isNull);
      expect(await storage.itemPhotos.load('old'), isNull);
      expect(find.text('Add photo'), findsOneWidget);
    });

    testWidgets("credits the product database that filled the item in, with a link to the item's page", (tester) async {
      await open(
        tester,
        product: makeProduct(id: 'cam', barcode: '4549292157246', name: 'Camera', change: (p) => p.copyWith(resolved: true)),
      );

      await openDetails(tester, 'Camera');

      expect(
        tester.getSemantics(find.bySemanticsLabel(productCreditText)).getSemanticsData().linkUrl,
        Uri.parse('https://world.openfoodfacts.org/product/4549292157246'),
      );
    });

    testWidgets('credits no database for an item added by name', (tester) async {
      await open(
        tester,
        product: makeProduct(id: 'socks', barcode: itemCode('Socks'), name: 'Socks', change: (p) => p.copyWith(resolved: true)),
      );

      await openDetails(tester, 'Socks');

      expect(find.text('Added by photo or by name'), findsOneWidget);
      expect(find.bySemanticsLabel(productCreditText), findsNothing);
    });

    testWidgets('does nothing for an item that is no longer in the bag', (tester) async {
      await pumpScreen(
        tester,
        storage: seedBags(luggages: [makeLuggage(id: 'bag-1')]),
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showItemDetailsSheet(context, luggageId: 'bag-1', productId: 'gone'),
            child: const Text('Open'),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Done'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  test('parseWhole reads whole numbers above zero and below the limit', () {
    expect(parseWhole('', 100), isNull);
    expect(parseWhole(' 350 ', 1000), 350);
    expect(parseWhole('12,6', 100), 13);
    expect(parseWhole('0', 100)!.isNaN, isTrue);
    expect(parseWhole('100', 100)!.isNaN, isTrue);
    expect(parseWhole('lots', 100)!.isNaN, isTrue);
  });
}
