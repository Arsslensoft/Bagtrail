import 'package:bagtrail/features/allowance/allowance_sheet.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../luggage/bag_helpers.dart';

const _bagUrl = '/trips/trip-1/luggage/bag-1';

void main() {
  Future<ProviderContainer> open(WidgetTester tester, {LuggageKind? kind}) async {
    useTallScreen(tester);
    final (container, _) = await pumpApp(
      tester,
      location: _bagUrl,
      storage: seedBags(
        trips: [
          makeTrip(
            id: 'trip-1',
            change: (t) => t.copyWith(flightNumber: 'LH714'),
          ),
        ],
        luggages: [
          makeLuggage(
            id: 'bag-1',
            name: 'Big suitcase',
            products: [
              makeProduct(id: 'laptop', name: 'Laptop', change: (p) => p.copyWith(weightGrams: 1500)),
              makeProduct(id: 'pb', barcode: '222', name: 'Power bank'),
              makeProduct(
                id: 'sh',
                barcode: '333',
                name: 'Shampoo',
                change: (p) => p.copyWith(netContent: '250 ml'),
              ),
            ],
            change: (l) => l.copyWith(kind: kind),
          ),
        ],
      ),
      overrides: [...FakeScanner().overrides],
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pumpAndSettle();
  }

  Finder card() => find.bySemanticsLabel(RegExp(r'^Weight and rules: '));

  group('weight and rules on the bag page', () {
    testWidgets('asks how the bag flies, then checks it against the airline', (tester) async {
      final container = await open(tester);

      await tap(tester, find.text('Checked'));

      expect(storedBag(container).kind, LuggageKind.checked);
      // 1.5 kg laptop + 250 g power bank + 295 g shampoo + 4 kg empty bag.
      expect(find.bySemanticsLabel('Weight and rules: about 6 kg of 23 kg, 2 to check'), findsOneWidget);
      expect(find.text('Checked bag · Lufthansa economy · typical limit'), findsOneWidget);
      expect(inRow('Power bank', find.text('Cabin only')), findsOneWidget);
      expect(inRow('Laptop', find.text('Better in cabin')), findsOneWidget);
    });

    testWidgets('flags liquids over 100 ml in a cabin bag', (tester) async {
      await open(tester, kind: LuggageKind.cabin);

      expect(inRow('Shampoo', find.text('Over 100 ml')), findsOneWidget);
      expect(inRow('Power bank', find.text('Cabin only')), findsNothing);
    });

    testWidgets('takes the traveller’s own limit and empty bag weight', (tester) async {
      final container = await open(tester, kind: LuggageKind.checked);

      await tap(tester, card());
      expect(find.text('Lufthansa · Economy'), findsOneWidget);
      expect(find.text('Not allowed in checked bags: Power bank'), findsOneWidget);

      await type(tester, 'Weight limit', '5');
      await type(tester, 'Empty bag', '3,6');
      await tap(tester, find.text('Done'));

      final bag = storedBag(container);
      expect((bag.allowanceKg, bag.emptyWeightKg), (5, 3.6));
      expect(find.bySemanticsLabel('Weight and rules: about 5.6 kg of 5 kg, 2 to check'), findsOneWidget);
    });

    testWidgets('opens an item from the heaviest items to weigh it', (tester) async {
      await open(tester, kind: LuggageKind.checked);

      await tap(tester, card());
      await tap(tester, find.bySemanticsLabel('Shampoo, about 295 g. Enter its weight'));

      expect(find.text('Weight of one'), findsOneWidget);
      expect(find.text('About 295 g if left empty, from the pack size.'), findsOneWidget);
    });

    testWidgets('switches the bag between checked and cabin', (tester) async {
      final container = await open(tester, kind: LuggageKind.checked);

      await tap(tester, card());
      await tap(tester, find.text('Cabin'));

      expect(storedBag(container).kind, LuggageKind.cabin);
      expect(find.textContaining(RegExp(r'^Over 100 ml: Shampoo')), findsOneWidget);
    });

    testWidgets('says how far over the limit the bag is', (tester) async {
      final container = await open(tester, kind: LuggageKind.checked);

      await tap(tester, card());
      await type(tester, 'Weight limit', '5');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      expect(storedBag(container).allowanceKg, 5);
      expect(find.text('1 kg over the 5 kg limit'), findsOneWidget);
      expect(find.bySemanticsLabel('Share of the weight limit used'), findsOneWidget);
    });

    testWidgets('drops a limit it cannot read', (tester) async {
      final container = await open(tester, kind: LuggageKind.checked);

      await tap(tester, card());
      await type(tester, 'Weight limit', '250');
      expect(find.text('Kilograms, up to 100.'), findsOneWidget);
      await tap(tester, find.text('Done'));

      expect(storedBag(container).allowanceKg, isNull);
    });
  });

  test('parseKg reads kilograms up to 100, to a tenth', () {
    expect(parseKg(''), isNull);
    expect(parseKg('23,5'), 23.5);
    expect(parseKg('7.25'), 7.3);
    expect(parseKg('0')!.isNaN, isTrue);
    expect(parseKg('101')!.isNaN, isTrue);
    expect(parseKg('heavy')!.isNaN, isTrue);
  });
}
