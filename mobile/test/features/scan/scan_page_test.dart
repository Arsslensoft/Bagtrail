import 'dart:async';

import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/luggage/product_credit.dart';
import 'package:bagtrail/features/luggage/qr_transfer.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../luggage/bag_helpers.dart';

const _scanUrl = '/trips/trip-1/luggage/bag-1/scan';

void main() {
  late FakeScanner scanner;
  late FakeProductList list;

  setUp(() {
    scanner = FakeScanner();
    list = FakeProductList();
  });

  Future<(ProviderContainer, GoRouter)> open(WidgetTester tester, {String location = _scanUrl, List<Luggage>? luggages}) async {
    useTallScreen(tester, size: const Size(420, 1400));
    final result = await pumpApp(
      tester,
      location: location,
      storage: seedBags(
        trips: [makeTrip(id: 'trip-1')],
        luggages: luggages ?? [makeLuggage(id: 'bag-1', name: 'Carry-on')],
      ),
      overrides: [list.asOverride, ...scanner.overrides],
    );
    await tester.pumpAndSettle();
    return result;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> scan(WidgetTester tester, String value, {ScanFormat format = ScanFormat.ean13}) async {
    await scanner.emitScan(tester, value, format: format);
    await tester.pumpAndSettle();
  }

  group('scan page', () {
    testWidgets('says so when the bag does not exist', (tester) async {
      await open(tester, location: '/trips/trip-1/luggage/missing/scan');

      expect(find.text('Luggage not found.'), findsOneWidget);
    });

    testWidgets('adds a scanned product at once, then fills in its details', (tester) async {
      final (container, _) = await open(tester);
      expect(find.text('Scanning for Carry-on'), findsOneWidget);

      await scanner.emitScan(tester, nutella);

      expect(storedProducts(container).single.barcode, nutella);
      expect(storedProducts(container).single.quantity, 1);
      await tester.pumpAndSettle();
      expect(find.text('Nutella'), findsOneWidget);
      final product = storedProducts(container).single;
      expect((product.name, product.brand, product.netContent, product.resolved), ('Nutella', 'Ferrero', '400 g', true));
      expect(scanner.beeper.beeps, 1);
    });

    testWidgets('counts a repeat scan as one more of the same product', (tester) async {
      final (container, _) = await open(tester);

      await scan(tester, nutella);
      expect(find.text('Nutella'), findsOneWidget);
      await scan(tester, nutella);

      expect(storedProducts(container).single.quantity, 2);
      expect(find.text('1 product · 2 items'), findsOneWidget);
    });

    testWidgets('keeps what the traveller changed on a found item when it is scanned again', (tester) async {
      final (container, _) = await open(tester);
      await scan(tester, nutella);
      final found = storedProducts(container).single;
      container.read(tripsRepositoryProvider).updateProduct('bag-1', found.id, (p) => p.copyWith(name: 'Hazelnut spread'));

      await scan(tester, nutella);

      final product = storedProducts(container).single;
      expect((product.name, product.brand, product.quantity), ('Hazelnut spread', 'Ferrero', 2));
    });

    testWidgets('keeps a name given to an unknown product once the list knows it', (tester) async {
      final (container, _) = await open(
        tester,
        luggages: [
          makeLuggage(
            id: 'bag-1',
            name: 'Carry-on',
            products: [makeProduct(id: 'jar', barcode: nutella, name: 'Choc spread', change: (p) => p.copyWith(resolved: false))],
          ),
        ],
      );

      await scan(tester, nutella);

      final product = storedProducts(container).single;
      expect((product.name, product.brand, product.resolved, product.quantity), ('Choc spread', 'Ferrero', true, 2));
    });

    testWidgets('fills an item in when the list is read after the page closed', (tester) async {
      final (container, router) = await open(tester);
      list.hold = Completer();

      // Pumped by hand: the spinner never settles while the list is read.
      await scanner.emitScan(tester, nutella);
      await tester.pump();
      expect(find.text('Looking up 1 barcode…'), findsOneWidget);
      await tester.tap(find.byTooltip('Close scanner'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(router.state.uri.path, '/trips/trip-1/luggage/bag-1');
      expect(find.text('Scanning for Carry-on'), findsNothing);
      list.hold!.complete();
      await tester.pumpAndSettle();

      final product = storedProducts(container).single;
      expect((product.name, product.brand, product.resolved), ('Nutella', 'Ferrero', true));
    });

    testWidgets('keeps an unknown barcode, marked as unresolved', (tester) async {
      final (container, _) = await open(tester);

      await scan(tester, unknownBarcode);

      final product = storedProducts(container).single;
      expect((product.resolved, product.description), (false, 'Barcode: $unknownBarcode'));
      expect(find.textContaining('Looking up'), findsNothing);
      expect(find.text(unknownBarcode), findsOneWidget);
      expect(find.text('Not in the product list'), findsOneWidget);
    });

    testWidgets('credits the product list once it fills an item in', (tester) async {
      await open(tester);

      await scan(tester, unknownBarcode);
      await scanner.emitScan(tester, 'Passport', format: ScanFormat.qrCode);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(productCreditText), findsNothing);

      await scan(tester, nutella);
      expect(find.bySemanticsLabel(productCreditText), findsOneWidget);
    });

    testWidgets('names an unknown product by hand', (tester) async {
      final (container, _) = await open(tester);
      await scan(tester, unknownBarcode);

      await tap(tester, find.byTooltip('Name $unknownBarcode'));
      expect(find.text('Unknown Product'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Product name'), 'Cola');
      await tester.pump();
      await tap(tester, find.text('Add Product'));

      expect(storedProducts(container).single.name, 'Cola');
      expect(find.text('Cola'), findsOneWidget);
    });

    testWidgets('knows a product by the name the traveller gave it before', (tester) async {
      final (container, _) = await open(tester);
      await scan(tester, unknownBarcode);
      await tap(tester, find.byTooltip('Name $unknownBarcode'));
      await tester.enterText(find.widgetWithText(TextField, 'Product name'), 'Harissa');
      await tester.pump();
      await tap(tester, find.text('Add Product'));
      container.read(tripsRepositoryProvider).removeProduct('bag-1', storedProducts(container).single.id);
      await tester.pumpAndSettle();
      expect(storedProducts(container), isEmpty);

      await scan(tester, unknownBarcode);

      expect(storedProducts(container).single.name, 'Harissa');
      expect(find.text('Harissa'), findsOneWidget);
    });

    testWidgets('adds the text of a plain QR code without looking it up', (tester) async {
      final (container, _) = await open(tester);

      await scanner.emitScan(tester, 'Passport', format: ScanFormat.qrCode);

      expect(find.text('"Passport" added'), findsOneWidget);
      final product = storedProducts(container).single;
      expect((product.barcode, product.name, product.resolved), ('Passport', 'Passport', true));
      await tester.pumpAndSettle();
    });

    for (final format in [ScanFormat.aztec, ScanFormat.dataMatrix, ScanFormat.qrCode, ScanFormat.pdf417]) {
      testWidgets('turns away a boarding pass read as ${format.label}, neither adding nor looking it up', (tester) async {
        final (container, _) = await open(tester);

        await scanner.emitScan(tester, iataSampleBoardingPass, format: format);

        expect(find.text("That's a boarding pass. Add it on the bag's page."), findsOneWidget);
        expect(storedProducts(container), isEmpty);
        await tester.pumpAndSettle();
      });
    }

    testWidgets("adds a code that isn't a product's barcode by its text, without looking it up", (tester) async {
      final (container, _) = await open(tester);

      await scanner.emitScan(tester, 'SKU-4471', format: ScanFormat.code128);

      expect(find.text('"SKU-4471" added'), findsOneWidget);
      final product = storedProducts(container).single;
      expect((product.barcode, product.name, product.resolved), ('SKU-4471', 'SKU-4471', true));
      await tester.pumpAndSettle();
    });

    testWidgets('imports another bag from its QR code, as the code has it', (tester) async {
      final (container, _) = await open(tester);
      final otherBag = makeLuggage(
        id: 'other',
        name: 'Partner bag',
        products: [
          makeProduct(barcode: nutella, name: 'Choc spread', quantity: 2),
          makeProduct(
            barcode: '999',
            name: 'Mystery jar',
            change: (p) => p.copyWith(resolved: false, description: 'Found at a market'),
          ),
        ],
      );

      await scan(tester, encodeLuggagePayload(otherBag), format: ScanFormat.qrCode);

      expect(find.text('Import from QR Code'), findsOneWidget);
      expect(find.text('Partner bag · 2 products into Carry-on'), findsOneWidget);
      expect(find.text('Choc spread'), findsOneWidget);

      await tap(tester, find.text('Import all'));

      expect(find.text('Imported 2 products from QR code'), findsOneWidget);
      final products = storedProducts(container);
      expect(
        [for (final p in products) (p.barcode, p.name, p.brand, p.quantity, p.resolved, p.description)],
        [(nutella, 'Choc spread', null, 2, true, null), ('999', 'Mystery jar', null, 1, false, 'Found at a market')],
      );
    });

    testWidgets('adds the imported quantity to an item the bag already holds', (tester) async {
      final (container, _) = await open(
        tester,
        luggages: [
          makeLuggage(
            id: 'bag-1',
            name: 'Carry-on',
            products: [makeProduct(id: 'mine', barcode: nutella, name: 'Nutella')],
          ),
        ],
      );
      final otherBag = makeLuggage(
        products: [makeProduct(barcode: nutella, name: 'Nutella', quantity: 2)],
      );

      await scan(tester, encodeLuggagePayload(otherBag), format: ScanFormat.qrCode);
      await tap(tester, find.text('Import all'));

      final product = storedProducts(container).single;
      expect((product.id, product.quantity), ('mine', 3));
    });

    testWidgets('ignores scans while an import is waiting for confirmation', (tester) async {
      final (container, _) = await open(tester);
      final otherBag = makeLuggage(
        products: [makeProduct(barcode: '999', name: 'Mystery', change: (p) => p.copyWith(resolved: false))],
      );

      await scan(tester, encodeLuggagePayload(otherBag), format: ScanFormat.qrCode);
      expect(find.text('Import from QR Code'), findsOneWidget);
      await scan(tester, nutella);

      expect(storedProducts(container), isEmpty);
    });

    testWidgets('imports a bag split over several QR codes, scanned in any order', (tester) async {
      final (container, _) = await open(tester);
      final bigBag = makeLuggage(
        id: 'big',
        name: 'Big bag',
        products: [
          for (var i = 0; i < 80; i++)
            makeProduct(
              id: 'p$i',
              barcode: '20000000000${i.toString().padLeft(2, '0')}',
              name: 'Item $i with a long enough name to need several codes',
            ),
        ],
      );
      final parts = getQRPayloads(bigBag);
      expect(parts.length, greaterThan(2));

      await scan(tester, parts.last, format: ScanFormat.qrCode);
      await scan(tester, parts.last, format: ScanFormat.qrCode);
      expect(find.text('Multi-part QR: 1/${parts.length} scanned'), findsOneWidget);
      expect(find.text('Still needed: ${[for (var i = 1; i < parts.length; i++) '#$i'].join(', ')}'), findsOneWidget);
      for (final part in parts.sublist(0, parts.length - 1)) {
        await scan(tester, part, format: ScanFormat.qrCode);
      }

      expect(find.text('Import from QR Code'), findsOneWidget);
      await tap(tester, find.text('Import all'));

      expect(find.text('Imported 80 products from QR code'), findsOneWidget);
      expect([for (final p in storedProducts(container)) p.barcode], [for (final p in bigBag.products) p.barcode]);
    });

    testWidgets('lets a split code be given up', (tester) async {
      await open(tester);
      final parts = getQRPayloads(
        makeLuggage(
          products: [
            for (var i = 0; i < 40; i++)
              makeProduct(id: 'p$i', barcode: '30000000000$i', name: 'Item $i with a long enough name to need several codes'),
          ],
        ),
      );

      await scan(tester, parts.first, format: ScanFormat.qrCode);
      await tap(tester, find.text('Cancel'));

      expect(find.textContaining('Multi-part QR'), findsNothing);
    });

    testWidgets('takes an item out of the session, offering an undo', (tester) async {
      final (container, _) = await open(tester);
      await scan(tester, nutella);

      await tap(tester, find.byTooltip('Remove Nutella'));

      expect(storedProducts(container), isEmpty);
      expect(find.text('Removed Nutella'), findsOneWidget);
      await tap(tester, find.text('Undo'));
      expect(storedProducts(container).single.name, 'Nutella');
    });

    testWidgets('scans into another bag of the trip', (tester) async {
      final (container, router) = await open(
        tester,
        luggages: [
          makeLuggage(id: 'bag-1', name: 'Carry-on'),
          makeLuggage(id: 'bag-2', name: 'Big suitcase', color: '#7CC4FF'),
        ],
      );

      await tap(tester, find.bySemanticsLabel('Scanning into Carry-on. Change bag'));
      await tap(tester, find.text('Big suitcase'));

      expect(router.state.uri.path, '/trips/trip-1/luggage/bag-2/scan');
      expect(find.text('Scanning for Big suitcase'), findsOneWidget);
      await scan(tester, nutella);
      expect(storedProducts(container, 'bag-2').single.name, 'Nutella');
      expect(storedProducts(container), isEmpty);
    });

    testWidgets('turns the torch on and off', (tester) async {
      await open(tester);

      await tap(tester, find.byTooltip('Torch'));
      expect(scanner.current.torchCalls.last, isTrue);
      await tap(tester, find.byTooltip('Torch'));
      expect(scanner.current.torchCalls.last, isFalse);
    });

    testWidgets('goes back to the bag when closed', (tester) async {
      final (_, router) = await open(tester);

      await tap(tester, find.byTooltip('Close scanner'));

      expect(router.state.uri.path, '/trips/trip-1/luggage/bag-1');
    });

    testWidgets('returns to the trip when done', (tester) async {
      final (_, router) = await open(tester);

      await tap(tester, find.text('Done'));

      expect(router.state.uri.path, '/trips/trip-1');
    });
  });
}
