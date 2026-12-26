import 'dart:convert';

import 'package:bagtrail/features/luggage/luggage_detail_page.dart';
import 'package:bagtrail/features/luggage/product_credit.dart';
import 'package:bagtrail/features/luggage/product_item.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/features/trips/travel_docs.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'bag_helpers.dart';

const _bagUrl = '/trips/trip-1/luggage/bag-1';

void main() {
  late FakeScanner scanner;
  late FakeSharer sharer;
  late List<Uri> opened;

  setUp(() {
    scanner = FakeScanner();
    sharer = FakeSharer();
    opened = [];
  });

  Luggage bag({List<Luggage Function(Luggage)> changes = const []}) {
    var luggage = makeLuggage(
      id: 'bag-1',
      name: 'Carry-on',
      products: [
        makeProduct(id: 'choc', barcode: '111', name: 'Dark chocolate', quantity: 2),
        makeProduct(id: 'pb', barcode: '222', name: 'Power bank'),
      ],
    );
    for (final change in changes) {
      luggage = change(luggage);
    }
    return luggage;
  }

  Future<(ProviderContainer, GoRouter)> open(WidgetTester tester, {Luggage? luggage, String location = _bagUrl}) async {
    useTallScreen(tester);
    final (container, router) = await pumpApp(
      tester,
      location: location,
      storage: seedBags(
        trips: [
          makeTrip(
            id: 'trip-1',
            change: (t) => t.copyWith(toAirportCode: 'SYD'),
          ),
        ],
        luggages: [luggage ?? bag()],
      ),
      overrides: [...scanner.overrides, sharer.asOverride, externalUrlOpenerProvider.overrideWithValue((url) async => opened.add(url))],
    );
    await tester.pumpAndSettle();
    return (container, router);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    // In the middle of the screen, clear of the top bar and the dock that float over the page.
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test("tagDate prints the departure day on the departure airport's clock", () {
    // 00:30 on 2 November in Tokyo, still the 1st in Paris.
    final trip = makeTrip(
      change: (t) => t.copyWith(departureAt: '2026-11-01T15:30:00.000Z', departureZone: 'Asia/Tokyo'),
    );
    expect(tagDate(trip, phone: 'Europe/Paris'), '2 NOV');
    expect(tagDate(trip.copyWith(departureZone: null), phone: 'Europe/Paris'), '1 NOV');
    expect(tagDate(makeTrip()), isNull);
    expect(tagDate(null), isNull);
  });

  group('luggage detail page', () {
    testWidgets('says so when the bag does not exist', (tester) async {
      await open(tester, location: '/trips/trip-1/luggage/missing');

      expect(find.text('Luggage not found.'), findsOneWidget);
      expect(find.text('Go back'), findsOneWidget);
    });

    testWidgets('lists the products with counts', (tester) async {
      await open(tester);

      expect(find.bySemanticsLabel('Carry-on'), findsWidgets);
      expect(find.text('Carry-on'), findsOneWidget);
      expect(find.text('2 products'), findsOneWidget);
      expect(find.text('3 items'), findsOneWidget);
      expect(find.text('Dark chocolate'), findsOneWidget);
      expect(find.text('Power bank'), findsOneWidget);
    });

    testWidgets('tags products with customs hints for the destination', (tester) async {
      await open(tester);

      expect(inRow('Dark chocolate', find.text('Biosecurity')), findsOneWidget);
      // Sydney resolves to AU, which adds strict quarantine once the lookup finishes.
      expect(inRow('Dark chocolate', find.text('Strict Quarantine')), findsOneWidget);
      expect(inRow('Power bank', find.text('Battery Control')), findsOneWidget);
    });

    testWidgets('counts each item to declare once, and not electronics', (tester) async {
      await open(
        tester,
        luggage: makeLuggage(
          products: [
            makeProduct(id: 'laptop', barcode: '1', name: 'Laptop'),
            makeProduct(id: 'pills', barcode: '2', name: 'Paracetamol'),
            makeProduct(id: 'butter', barcode: '3', name: 'Butter', quantity: 2),
          ],
        ),
      );

      expect(find.bySemanticsLabel('2 to declare'), findsOneWidget);
      expect(inRow('Laptop', find.text('Battery Control')), findsOneWidget);
      expect(inRow('Laptop', find.text('Declare')), findsNothing);
    });

    testWidgets('increases a quantity', (tester) async {
      final (container, _) = await open(tester);

      await tap(tester, inRow('Dark chocolate', find.byTooltip('Increase')));

      expect(find.text('4 items'), findsOneWidget);
      expect(storedProducts(container).firstWhere((p) => p.id == 'choc').quantity, 3);
    });

    testWidgets('sets a quantity typed in by hand', (tester) async {
      final (container, _) = await open(tester);

      await tap(tester, inRow('Dark chocolate', find.bySemanticsLabel('Quantity 2, edit')));
      await tester.enterText(inRow('Dark chocolate', find.byType(TextField)), '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('8 items'), findsOneWidget);
      expect(storedProducts(container).firstWhere((p) => p.id == 'choc').quantity, 7);
    });

    testWidgets('removes a product at once, offering an undo', (tester) async {
      final (container, _) = await open(tester);

      await tap(tester, inRow('Power bank', find.byTooltip('Remove product')));

      expect(find.byWidgetPredicate((w) => w is ProductItem && w.product.name == 'Power bank'), findsNothing);
      expect(find.text('1 product'), findsOneWidget);
      expect([for (final p in storedProducts(container)) p.id], ['choc']);
      expect(find.text('Removed Power bank'), findsOneWidget);
    });

    testWidgets('puts a removed product back on undo', (tester) async {
      final (container, _) = await open(tester);

      await tap(tester, inRow('Power bank', find.byTooltip('Remove product')));
      await tap(tester, find.text('Undo'));

      expect(find.text('Power bank'), findsOneWidget);
      expect([for (final p in storedProducts(container)) p.id], ['choc', 'pb']);
    });

    testWidgets('credits the product databases once one has filled an item in', (tester) async {
      await open(tester);
      expect(find.bySemanticsLabel(productCreditText), findsNothing);
      await settleUnmount(tester);

      await open(
        tester,
        luggage: bag(
          changes: [
            (l) => l.copyWith(products: [for (final p in l.products) p.id == 'pb' ? p.copyWith(resolved: true) : p]),
          ],
        ),
      );
      expect(find.bySemanticsLabel(productCreditText), findsOneWidget);
    });

    testWidgets('offers scanning for an empty bag', (tester) async {
      final (_, router) = await open(
        tester,
        luggage: bag(changes: [(l) => l.copyWith(products: [])]),
      );

      expect(find.text('No products yet'), findsOneWidget);
      final qr = tester.widget<DockIconButton>(find.byWidgetPredicate((w) => w is DockIconButton && w.label == 'QR Code'));
      expect(qr.onPressed, isNull);

      await tap(tester, find.text('Start scanning'));

      expect(find.text('Scanning for Carry-on'), findsOneWidget);
      expect(router.state.uri.path, '$_bagUrl/scan');
    });

    group('baggage tag', () {
      Future<void> openTagTab(WidgetTester tester) => tap(tester, find.text('Tag & pass'));
      final field = find.byKey(const Key('baggage-tag-number'));

      testWidgets('assigns a tag, showing the airline while typing', (tester) async {
        final (container, _) = await open(tester);
        await openTagTab(tester);

        await tap(tester, find.text('Assign baggage tag'));
        await tester.enterText(field, '0220123456');
        await tester.pumpAndSettle();

        expect(tester.widget<TextField>(field).controller!.text, '0 220 123456');
        expect(find.textContaining('Turkish Airlines', findRichText: true), findsOneWidget);

        await tap(tester, find.text('Save'));

        expect(find.text('0 220 123456'), findsOneWidget);
        expect(field, findsNothing);
        expect(storedBag(container).baggageTag, '0220123456');
      });

      testWidgets('discards a partial tag', (tester) async {
        final (container, _) = await open(tester);
        await openTagTab(tester);

        await tap(tester, find.text('Assign baggage tag'));
        await tester.enterText(field, '0220');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(find.text('Assign baggage tag'), findsOneWidget);
        expect(storedBag(container).baggageTag, isNull);
      });

      testWidgets('removes a saved tag', (tester) async {
        final (container, _) = await open(
          tester,
          luggage: bag(changes: [(l) => l.copyWith(baggageTag: '0057123456')]),
        );
        await openTagTab(tester);

        expect(find.textContaining('KLM Royal Dutch Airlines', findRichText: true), findsOneWidget);
        await tap(tester, find.byTooltip('Remove baggage tag'));

        expect(find.text('Assign baggage tag'), findsOneWidget);
        expect(storedBag(container).baggageTag, isNull);
      });

      testWidgets('fills the number in from the scanned tag', (tester) async {
        final (container, _) = await open(tester);
        await openTagTab(tester);

        await tap(tester, find.text('Scan tag'));
        await scanner.emitScan(tester, '12345', format: ScanFormat.itf);
        expect(find.text("That isn't a bag tag number."), findsOneWidget);
        await scanner.emitScan(tester, '0220123456', format: ScanFormat.itf);
        await tester.pumpAndSettle();

        expect(tester.widget<TextField>(field).controller!.text, '0 220 123456');
        await tap(tester, find.text('Save'));
        expect(storedBag(container).baggageTag, '0220123456');
      });
    });

    group('boarding pass', () {
      testWidgets('keeps a scanned pass, and tracks its flight', (tester) async {
        final (container, _) = await open(tester);
        await tap(tester, find.text('Tag & pass'));

        await tap(tester, find.text('Scan boarding pass'));
        await scanner.emitScan(tester, '5000159407236');
        expect(find.text("That isn't a boarding pass."), findsOneWidget);
        await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
        await tester.pumpAndSettle();

        expect(storedBag(container).boardingPass, iataSampleBoardingPass);
        expect(find.text('DESMARAIS / LUC'), findsOneWidget);
        expect(find.text('AC834'), findsOneWidget);
        expect(find.text('1A'), findsOneWidget);

        await tap(tester, find.text('Track on FlightAware'));
        expect(opened, [Uri.parse('https://flightaware.com/live/flight/AC834')]);
      });

      testWidgets('removes the pass', (tester) async {
        final (container, _) = await open(
          tester,
          luggage: bag(changes: [(l) => l.copyWith(boardingPass: iataSampleBoardingPass)]),
        );
        await tap(tester, find.text('Tag & pass'));

        await tap(tester, find.byTooltip('Remove boarding pass'));

        expect(storedBag(container).boardingPass, isNull);
        expect(find.text('Scan boarding pass'), findsOneWidget);
      });
    });

    group('bag options', () {
      testWidgets('saves the bag as a lo-bag file', (tester) async {
        await open(tester);

        await tap(tester, find.byTooltip('Save as JSON'));

        final (file, copy) = sharer.shared.single;
        expect(file.fileName, 'Carry_on_2026-10-15.json');
        expect(copy.title, 'Bag export: Carry-on');
        final json = jsonDecode(utf8.decode(file.bytes)) as Map<String, Object?>;
        expect(json['app'], 'lo-bag');
        expect((json['luggage'] as Map)['name'], 'Carry-on');
      });

      testWidgets('deletes the bag after asking, and goes back to the trip', (tester) async {
        final (container, router) = await open(tester);

        await tap(tester, find.byTooltip('Delete'));
        expect(find.text('Delete luggage?'), findsOneWidget);
        await tap(tester, find.widgetWithText(AppButton, 'Delete').last);

        expect(router.state.uri.path, Routes.trip('trip-1'));
        expect(() => storedBag(container), throwsA(anything));
      });
    });

    testWidgets('filters the items by customs tag', (tester) async {
      await open(tester);

      await tap(tester, find.bySemanticsLabel('Battery Control, 1'));

      expect(find.text('Power bank'), findsOneWidget);
      expect(find.text('Dark chocolate'), findsNothing);

      await tap(tester, find.bySemanticsLabel('All, 2'));
      expect(find.text('Dark chocolate'), findsOneWidget);
    });
  });
}
