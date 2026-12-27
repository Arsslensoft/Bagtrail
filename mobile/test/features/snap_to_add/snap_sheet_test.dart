import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/features/snap_to_add/recognizer.dart';
import 'package:bagtrail/features/snap_to_add/snap_sheet.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_camera.dart';
import '../../fakes/fake_recognizer.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../luggage/bag_helpers.dart';

const _bagUrl = '/trips/trip-1/luggage/bag-1';

void main() {
  late FakeCamera camera;
  late FakeRecognizer recognizer;

  setUp(() {
    camera = FakeCamera();
    recognizer = FakeRecognizer([const Suggestion('Sunglasses', 0.9), const Suggestion('Glasses', 0.06)]);
  });

  Future<(ProviderContainer, AppStorage)> open(
    WidgetTester tester, {
    List<Product>? products,
    String location = _bagUrl,
    BlobStore? itemPhotos,
  }) async {
    useTallScreen(tester);
    final seeded = seedBags(
      trips: [makeTrip(id: 'trip-1')],
      luggages: [
        makeLuggage(
          id: 'bag-1',
          name: 'Carry-on',
          products: products ?? [makeProduct(id: 'nutella', name: 'Nutella')],
        ),
      ],
    );
    final storage = itemPhotos == null ? seeded : withItemPhotos(seeded, itemPhotos);
    final (container, _) = await pumpApp(
      tester,
      location: location,
      storage: storage,
      overrides: [
        ...FakeScanner().overrides,
        camera.asOverride,
        recognizer.asOverride,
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

  Future<void> openSnap(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Snap to add'));
    expect(find.text('For things without a barcode, into Carry-on'), findsOneWidget);
  }

  Future<void> takePhoto(WidgetTester tester) async {
    await tap(tester, find.bySemanticsLabel(RegExp(r'^Take (a photo of the item|another photo)$')));
    await emitCapture(tester);
    await tester.pumpAndSettle();
  }

  Finder nameField() => find.widgetWithText(TextField, 'Name');
  String name(WidgetTester tester) => tester.widget<TextField>(nameField()).controller!.text;

  Product? item(ProviderContainer container, String name) => storedProducts(container).where((p) => p.name == name).firstOrNull;

  group('snap to add', () {
    testWidgets('names the item in the photo and adds it with the photo', (tester) async {
      final (container, storage) = await open(tester);
      await openSnap(tester);

      await takePhoto(tester);

      expect(tester.getSemantics(find.bySemanticsLabel('Sunglasses 90%')), isSemantics(isToggled: true));
      expect(name(tester), 'Sunglasses');
      expect(recognizer.photos.single, fakePhotoBytes);
      await tap(tester, find.text('Add Sunglasses'));

      expect(find.text('Sunglasses added. Snap the next one.'), findsOneWidget);
      final added = item(container, 'Sunglasses')!;
      expect(added.barcode, 'item:sunglasses');
      expect(added.quantity, 1);
      expect(added.resolved, isTrue);
      expect(await storage.itemPhotos.load(added.photoId!), fakePhotoBytes);
      // Ready for the next photo.
      expect(name(tester), '');
      expect(find.bySemanticsLabel('Take a photo of the item'), findsOneWidget);
    });

    testWidgets('adds the item with its photo when the sheet is closed while the photo saves', (tester) async {
      final photos = SlowPhotos();
      final (container, storage) = await open(tester, itemPhotos: photos);
      await openSnap(tester);
      await takePhoto(tester);

      // Pumped by hand: the busy button spins until the photo is saved.
      await tester.tap(find.text('Add Sunglasses'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnapSheet), findsNothing);
      photos.saved.complete();
      await tester.pumpAndSettle();

      final added = item(container, 'Sunglasses')!;
      expect(await storage.itemPhotos.load(added.photoId!), fakePhotoBytes);
    });

    testWidgets('closes the keyboard when the camera opens over it', (tester) async {
      await open(tester);
      await openSnap(tester);
      await tap(tester, nameField());
      await tester.enterText(nameField(), 'Hat');
      expect(tester.testTextInput.isVisible, isTrue);

      await tap(tester, find.bySemanticsLabel('Take a photo of the item'));

      expect(tester.testTextInput.isVisible, isFalse);
      expect(name(tester), 'Hat');
    });

    testWidgets('lets the traveller pick another suggestion or a common item', (tester) async {
      final (container, _) = await open(tester);
      await openSnap(tester);

      await takePhoto(tester);
      await tap(tester, find.bySemanticsLabel('Glasses 6%'));
      expect(name(tester), 'Glasses');

      await tap(tester, find.descendant(of: find.bySemanticsLabel('Common items'), matching: find.text('Phone charger')));
      await tap(tester, find.text('Add Phone charger'));

      expect(item(container, 'Phone charger'), isNotNull);
    });

    testWidgets('narrows the common items as the traveller types', (tester) async {
      await open(tester);
      await openSnap(tester);

      await tester.enterText(nameField(), 'char');
      await tester.pumpAndSettle();

      final common = find.descendant(of: find.bySemanticsLabel('Common items'), matching: find.byType(Text));
      expect([for (final text in tester.widgetList<Text>(common)) text.data], ['Phone charger', 'Laptop charger']);
    });

    testWidgets('adds by name alone, without a photo', (tester) async {
      final (container, storage) = await open(tester);
      await openSnap(tester);

      await tester.enterText(nameField(), 'Travel pillow');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final pillow = item(container, 'Travel pillow')!;
      expect(pillow.barcode, 'item:travel pillow');
      expect(pillow.photoId, isNull);
      expect(await storage.itemPhotos.listIds(), isEmpty);
      expect(camera.opens, 0);
    });

    testWidgets('counts the same item again as one more, keeping its first photo', (tester) async {
      final (container, storage) = await open(
        tester,
        products: [
          makeProduct(
            id: 'sg',
            barcode: 'item:sunglasses',
            name: 'Sunglasses',
            change: (p) => p.copyWith(photoId: 'first'),
          ),
        ],
      );
      await openSnap(tester);

      await takePhoto(tester);
      await tap(tester, find.text('Add Sunglasses'));

      expect(find.text('Sunglasses: 2 in the bag now. Snap the next one.'), findsOneWidget);
      final products = storedProducts(container);
      expect(products, hasLength(1));
      expect((products.single.id, products.single.quantity, products.single.photoId), ('sg', 2, 'first'));
      // The new photo was not needed, so it went.
      expect(await storage.itemPhotos.listIds(), isEmpty);
    });

    testWidgets('still adds the item when the device cannot recognise photos', (tester) async {
      recognizer.error = Exception('no SIMD');
      final (container, _) = await open(tester);
      await openSnap(tester);

      await takePhoto(tester);

      expect(find.textContaining('This device could not recognise the photo'), findsOneWidget);
      await tester.enterText(nameField(), 'Hat');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Add Hat'));
      expect(item(container, 'Hat')?.photoId, isNotNull);
    });

    testWidgets('says when nothing in the photo is a travel item', (tester) async {
      recognizer.suggestions = [];
      await open(tester);
      await openSnap(tester);

      await takePhoto(tester);

      expect(find.text('Not sure what this is. Pick or type its name.'), findsOneWidget);
      expect(name(tester), '');
      expect(find.text('Add to bag'), findsOneWidget);
    });

    testWidgets('snaps from the scanner too, and shows the item in the session list', (tester) async {
      await open(tester, location: '$_bagUrl/scan');

      await tap(tester, find.text('Snap'));
      expect(find.text('For things without a barcode, into Carry-on'), findsOneWidget);
      await takePhoto(tester);
      await tap(tester, find.text('Add Sunglasses'));
      await tap(tester, find.text('Done'));

      expect(find.byTooltip('Remove Sunglasses'), findsOneWidget);
      expect(find.text('item:sunglasses'), findsNothing);
    });
  });

  group('the add button', () {
    test('names the item, shortened past 18 characters', () {
      expect(snapAddLabel(''), 'Add to bag');
      expect(snapAddLabel(' Hat '), 'Add Hat');
      expect(snapAddLabel('A very long travel pillow'), 'Add A very long trave…');
    });

    test('offers every common item until the traveller types', () {
      expect(commonItemsFor('Sunglasses', typed: false), hasLength(28));
      expect(commonItemsFor('char', typed: true), ['Phone charger', 'Laptop charger']);
      expect(commonItemsFor('socks', typed: true), isEmpty);
    });
  });
}
