import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import 'bag_test.dart' show openBagApp, sampleBag, sampleBagStorage, tapCentred;

/// A checked bag for two weeks, weighed in part.
final _checkedBag = makeLuggage(
  id: 'bag-1',
  name: 'Big suitcase',
  color: '#7CC4FF',
  products: [
    makeProduct(id: 'laptop', barcode: 'item:laptop', name: 'Laptop', change: (p) => p.copyWith(weightGrams: 1500)),
    makeProduct(id: 'boots', barcode: 'item:hiking boots', name: 'Hiking boots', change: (p) => p.copyWith(weightGrams: 1350)),
    makeProduct(id: 'jeans', barcode: 'item:jeans', name: 'Jeans', quantity: 3),
    makeProduct(id: 'jumper', barcode: 'item:jumper', name: 'Jumper', quantity: 2),
    makeProduct(id: 'tshirt', barcode: 'item:t-shirt', name: 'T-shirt', quantity: 7),
    makeProduct(id: 'books', barcode: 'item:book', name: 'Book', quantity: 3),
    makeProduct(id: 'pb', barcode: '0848061073096', name: 'Power bank 10000 mAh'),
    makeProduct(
      id: 'shampoo',
      barcode: '3600523614458',
      name: 'Shampoo',
      change: (p) => p.copyWith(netContent: '400 ml'),
    ),
  ],
  change: (l) => l.copyWith(kind: LuggageKind.checked, allowanceKg: 12, emptyWeightKg: 4.6),
);

/// Renders the weight and rules check to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/allowance_test.dart
void main() {
  setUpAll(loadAppFonts);

  Future<void> openSheet(WidgetTester tester) async {
    await tapCentred(tester, find.bySemanticsLabel(RegExp(r'^Weight and rules: ')));
    await settleForScreenshot(tester);
  }

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('weight and rules, cabin bag, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness));
      await openSheet(tester);
      await takeScreenshot(tester, 'allowance_cabin_$scheme');
    });

    testWidgets('weight and rules, over the limit, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness, bags: [_checkedBag]));
      await openSheet(tester);
      await takeScreenshot(tester, 'allowance_over_$scheme');
    });
  }

  testWidgets('weight and rules, findings and heaviest items, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(tester, await sampleBagStorage(Brightness.dark, bags: [_checkedBag]));
    await openSheet(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'allowance_findings_dark');
  });

  testWidgets('weight and rules, asking how the bag flies, light', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(tester, await sampleBagStorage(Brightness.light, bags: [sampleBag(change: (l) => l.copyWith(kind: null))]));
    await takeScreenshot(tester, 'allowance_ask_light');
  });

  testWidgets('weight and rules at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBagApp(tester, await sampleBagStorage(Brightness.light, bags: [_checkedBag]));
    await openSheet(tester);
    await takeScreenshot(tester, 'allowance_large_text_light');
  });
}
