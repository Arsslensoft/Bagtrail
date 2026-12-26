import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_scanner.dart';
import '../features/luggage/bag_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

/// `app/e2e/scan.spec.ts`, through the real router: a fake camera and the
/// product list the app ships. Filling a trip in from a
/// boarding pass is the trips flow's.
void main() {
  Future<void> pumpBag(WidgetTester tester, AppStorage storage, FakeScanner scanner) async {
    useTallScreen(tester, size: const Size(420, 1400));
    await pumpApp(tester, location: '/trips/trip-1/luggage/bag-1', storage: storage, overrides: [...scanner.overrides]);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('with an empty bag', () {
    testWidgets('scans products into the bag and looks them up', (tester) async {
      final storage = seedBags(
        trips: [makeTrip(id: 'trip-1')],
        luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
      );
      final scanner = FakeScanner();
      await pumpBag(tester, storage, scanner);

      await tap(tester, find.text('Start scanning'));
      expect(find.text("Point at a barcode or a bag's QR code"), findsOneWidget);

      await scanner.emitScan(tester, nutella);
      await tester.pumpAndSettle();
      expect(find.text('Nutella'), findsOneWidget);

      await scanner.emitScan(tester, unknownBarcode);
      await tester.pumpAndSettle();
      expect(find.text('Not in the product list'), findsOneWidget);

      // Same barcode again: one more of the same product, not a new row.
      await scanner.emitScan(tester, nutella);
      await tester.pumpAndSettle();
      expect(find.text('2 products · 3 items'), findsOneWidget);

      await tap(tester, find.byTooltip('Close scanner'));
      expect(find.bySemanticsLabel('Carry-on'), findsOneWidget);

      // Opened again: the bag was kept.
      await pumpBag(tester, storage, FakeScanner());
      expect(find.text('Nutella'), findsOneWidget);
      expect(find.bySemanticsLabel('Quantity 2, edit'), findsOneWidget);
      expect(find.text(unknownBarcode), findsOneWidget);
      await settleUnmount(tester);
    });
  });
}
