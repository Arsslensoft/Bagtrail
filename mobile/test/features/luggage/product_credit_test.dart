import 'package:bagtrail/features/luggage/product_credit.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  group('fromProductDatabase', () {
    test('holds for a barcode the product list knew', () {
      expect(fromProductDatabase(makeProduct(change: (p) => p.copyWith(resolved: true))), isTrue);
    });

    for (final (label, product) in [
      ("a barcode the list doesn't know", makeProduct(change: (p) => p.copyWith(resolved: false))),
      ('a barcode not looked up', makeProduct()),
      (
        'a code added by its own text',
        makeProduct(barcode: 'BOARDING-123', name: 'BOARDING-123', change: (p) => p.copyWith(resolved: true)),
      ),
      ('an item added by name', makeProduct(barcode: itemCode('Socks'), name: 'Socks', change: (p) => p.copyWith(resolved: true))),
    ]) {
      test('does not hold for $label', () => expect(fromProductDatabase(product), isFalse));
    }
  });

  group('productCreditUrl', () {
    test("opens the product's page", () {
      expect(productCreditUrl('8410757001090'), Uri.parse('https://world.openfoodfacts.org/product/8410757001090'));
    });

    test('opens the home page without a barcode', () {
      expect(productCreditUrl(), Uri.parse('https://world.openfoodfacts.org'));
    });
  });

  group('ProductCredit', () {
    late List<Uri> opened;

    setUp(() => opened = []);

    Future<void> pumpCredit(WidgetTester tester, {String? barcode, bool fails = false}) => pumpScreen(
      tester,
      Scaffold(body: ProductCredit(barcode: barcode)),
      overrides: [
        productCreditOpenerProvider.overrideWithValue((url) async {
          if (fails) throw PlatformException(code: 'launch_failed');
          opened.add(url);
        }),
      ],
    );

    testWidgets('credits the contributors and the licence, as a link', (tester) async {
      await pumpCredit(tester);

      expect(find.textContaining('Open Food Facts contributors, under the Open Database License'), findsOneWidget);
      final link = tester.getSemantics(find.bySemanticsLabel(productCreditText));
      expect(link, isSemantics(isLink: true, hasTapAction: true));
      expect(link.getSemanticsData().linkUrl, productCreditUrl());
    });

    testWidgets("opens the product's page", (tester) async {
      await pumpCredit(tester, barcode: '3017620422003');

      await tester.tap(find.bySemanticsLabel(productCreditText));
      await tester.pump();

      expect(opened, [Uri.parse('https://world.openfoodfacts.org/product/3017620422003')]);
    });

    testWidgets('says so when the page cannot open', (tester) async {
      await pumpCredit(tester, fails: true);

      await tester.tap(find.bySemanticsLabel(productCreditText));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't open Open Food Facts."), findsOneWidget);
    });
  });
}
