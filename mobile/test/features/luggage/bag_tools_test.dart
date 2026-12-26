import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_camera.dart';
import '../../fakes/fake_recognizer.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'bag_helpers.dart';

const _bagUrl = '/trips/trip-1/luggage/bag-1';

/// The bag page's tools, which every traveller has.
void main() {
  Future<void> open(WidgetTester tester) async {
    useTallScreen(tester);
    await pumpApp(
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
            name: 'Carry-on',
            products: [
              makeProduct(
                id: 'sh',
                name: 'Shampoo',
                change: (p) => p.copyWith(netContent: '250 ml'),
              ),
            ],
            change: (l) => l.copyWith(kind: LuggageKind.cabin),
          ),
        ],
      ),
      overrides: [...FakeScanner().overrides, FakeCamera().asOverride, FakeRecognizer().asOverride],
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final snapSheet = find.text('For things without a barcode, into Carry-on');

  group('bag tools', () {
    testWidgets('shows the weight check and its chips at once', (tester) async {
      await open(tester);

      expect(find.bySemanticsLabel(RegExp(r'^Weight and rules: about ')), findsOneWidget);
      expect(inRow('Shampoo', find.text('Over 100 ml')), findsOneWidget);
    });

    testWidgets('opens snap to add at once', (tester) async {
      await open(tester);

      await tap(tester, find.byTooltip('Snap to add'));

      expect(snapSheet, findsOneWidget);
    });

    testWidgets('offers nothing to buy', (tester) async {
      await open(tester);

      expect(find.textContaining('Premium'), findsNothing);
      expect(find.textContaining('Unlock'), findsNothing);
    });

    testWidgets('opens the item details', (tester) async {
      await open(tester);

      await tap(tester, find.bySemanticsLabel('Details of Shampoo'));

      expect(find.text('Value of one'), findsOneWidget);
    });
  });
}
