import 'dart:async';

import 'package:bagtrail/features/luggage/qr_transfer.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_scanner.dart';
import '../features/luggage/bag_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import 'bag_test.dart' show openBagApp, sampleBag, sampleBagStorage, sampleProducts;

const _scanUrl = '/trips/trip-1/luggage/bag-1/scan';

List<Product> get _session => [
  for (final p in sampleProducts)
    if (['nutella', 'tshirt', 'unknown', 'passport'].contains(p.id)) p,
];

/// Renders the scan page and the import sheet to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/scan_test.dart
void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('scan session, $scheme', skip: !screenshotsEnabled, (tester) async {
      final scanner = FakeScanner(animated: true);
      // A list that is slow to be read: lookups stay pending.
      final list = FakeProductList()..hold = Completer();
      await openBagApp(
        tester,
        await sampleBagStorage(brightness, bags: [sampleBag(products: _session)]),
        location: _scanUrl,
        scanner: scanner,
        overrides: [list.asOverride],
      );
      await scanner.emitScan(tester, '5000159407236');
      await tester.pump(const Duration(milliseconds: 700));
      await takeScreenshot(tester, 'scan_session_$scheme');
      list.hold!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('scan import, $scheme', skip: !screenshotsEnabled, (tester) async {
      final scanner = FakeScanner();
      await openBagApp(tester, await sampleBagStorage(brightness), location: _scanUrl, scanner: scanner);
      final partner = makeLuggage(
        id: 'partner',
        name: "Sam's backpack",
        products: [
          makeProduct(id: 'a', barcode: nutella, name: 'Nutella', quantity: 2),
          makeProduct(
            id: 'b',
            barcode: '5449000000996',
            name: 'Cola',
            change: (p) => p.copyWith(resolved: false, description: 'Barcode: 5449000000996'),
          ),
          makeProduct(id: 'c', barcode: 'item:charger', name: 'Phone charger'),
          makeProduct(
            id: 'd',
            barcode: '3337875546430',
            name: 'Sun cream',
            change: (p) => p.copyWith(brand: 'La Roche-Posay'),
          ),
        ],
      );
      await scanner.emitScan(tester, encodeLuggagePayload(partner), format: ScanFormat.qrCode);
      await takeScreenshot(tester, 'scan_import_$scheme');
    });
  }

  testWidgets('scan session empty, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(
      tester,
      await sampleBagStorage(Brightness.dark, bags: [sampleBag(products: const [])]),
      location: _scanUrl,
    );
    await takeScreenshot(tester, 'scan_empty_dark');
  });

  testWidgets('scan collecting a split code, light', skip: !screenshotsEnabled, (tester) async {
    final scanner = FakeScanner();
    await openBagApp(tester, await sampleBagStorage(Brightness.light), location: _scanUrl, scanner: scanner);
    final big = makeLuggage(
      products: [
        for (var i = 0; i < 70; i++)
          makeProduct(id: 'p$i', barcode: '30000000000$i', name: 'Item $i with a long enough name to need several codes'),
      ],
    );
    final parts = getQRPayloads(big);
    await scanner.emitScan(tester, parts[1], format: ScanFormat.qrCode);
    await takeScreenshot(tester, 'scan_parts_light');
  });

  testWidgets('scan adding a QR code, dark', skip: !screenshotsEnabled, (tester) async {
    final scanner = FakeScanner();
    await openBagApp(
      tester,
      await sampleBagStorage(Brightness.dark, bags: [sampleBag(products: _session)]),
      location: _scanUrl,
      scanner: scanner,
    );
    await scanner.emitScan(tester, 'Gate snacks', format: ScanFormat.qrCode);
    await tester.pump(const Duration(milliseconds: 400));
    await takeScreenshot(tester, 'scan_added_dark');
  });

  testWidgets('scan into one of several bags, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(
      tester,
      await sampleBagStorage(
        Brightness.dark,
        bags: [
          sampleBag(products: _session),
          makeLuggage(id: 'bag-2', name: 'Big suitcase', color: '#7CC4FF'),
          makeLuggage(id: 'bag-3', name: 'Camera bag', color: '#FFB547'),
        ],
      ),
      location: _scanUrl,
    );
    await tester.tap(find.bySemanticsLabel('Scanning into Carry-on. Change bag'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'scan_bags_dark');
  });

  testWidgets('scan at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBagApp(
      tester,
      await sampleBagStorage(Brightness.light, bags: [sampleBag(products: _session)]),
      location: _scanUrl,
    );
    await takeScreenshot(tester, 'scan_large_text_light');
  });

  testWidgets('naming an unknown product, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(
      tester,
      await sampleBagStorage(Brightness.dark, bags: [sampleBag(products: _session)]),
      location: _scanUrl,
    );
    await tester.tap(find.byTooltip('Name 5449000000996'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'scan_name_dark');
  });
}
