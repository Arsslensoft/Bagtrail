import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/customs/customs_card.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/features/customs/customs_sheet.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/customs/customs_harness.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// The trip page's customs check: its card, and the sheet at work and with
/// what it found:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/customs_test.dart
void main() {
  setUpAll(loadAppFonts);

  final trip = makeTrip(
    id: 'trip-1',
    name: 'Sydney in spring',
    change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'SYD'),
  );
  final big = makeLuggage(
    name: 'Big suitcase',
    products: [
      wine,
      honey,
      makeProduct(id: 'p-chocolate', name: 'Dark chocolate', quantity: 3),
      makeProduct(id: 'p-perfume', name: 'Chanel perfume'),
    ],
  );
  final cabin = makeLuggage(
    id: 'bag-2',
    name: 'Carry-on',
    products: [
      makeProduct(id: 'p-power', name: 'Anker power bank'),
      makeProduct(id: 'p-pills', name: 'Ibuprofen tablets', quantity: 2),
      makeProduct(id: 'p-socks', name: 'Merino socks', quantity: 4),
    ],
  );

  AppStorage storage() => seedTrips(
    trips: [
      trip,
      makeTrip(
        id: 'trip-2',
        name: 'Tokyo',
        color: '#0EA5E9',
        change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'NRT'),
      ),
      makeTrip(
        id: 'trip-3',
        name: 'Weekend in Rome',
        color: '#F59E0B',
        change: (t) => t.copyWith(toAirportCode: 'FCO'),
      ),
    ],
    luggages: [
      big,
      cabin,
      makeLuggage(
        id: 'bag-3',
        tripId: 'trip-2',
        name: 'Backpack',
        products: [
          makeProduct(id: 'p-laptop', name: 'MacBook Air laptop'),
          makeProduct(id: 'p-vitamins', name: 'Vitamin D supplements'),
        ],
      ),
    ],
  );

  Future<ProviderContainer> pumpPage(WidgetTester tester, Brightness brightness, Widget page, {bool reducedMotion = true}) {
    usePhoneScreen(tester);
    return pumpScreen(tester, brightness: brightness, reducedMotion: reducedMotion, page, storage: storage());
  }

  Widget cardsPage() => AppPage(
    title: 'Customs',
    onBack: () {},
    children: const [
      SectionHeader(title: 'Ready to check', padding: EdgeInsets.fromLTRB(2, 20, 2, 12)),
      CustomsCard(tripId: 'trip-1'),
      SectionHeader(title: 'Checked'),
      CustomsCard(tripId: 'trip-2'),
      SectionHeader(title: 'No bags yet'),
      CustomsCard(tripId: 'trip-3'),
    ],
  );

  /// Runs the check of [tripId] while the fake clock moves on.
  Future<void> runCheck(WidgetTester tester, ProviderContainer container, String tripId) async {
    final run = container.read(customsFlowProvider(tripId).notifier).run();
    await tester.pump(const Duration(seconds: 1));
    await run;
  }

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('customs cards, $scheme', skip: !screenshotsEnabled, (tester) async {
      final container = await pumpPage(tester, brightness, cardsPage());
      await runCheck(tester, container, 'trip-2');
      await takeScreenshot(tester, 'customs_cards_$scheme');
    });

    testWidgets('customs check at work, $scheme', skip: !screenshotsEnabled, (tester) async {
      final container = await pumpPage(tester, brightness, CustomsSheet(tripId: 'trip-1', onRerun: () {}), reducedMotion: false);
      final run = container.read(customsFlowProvider('trip-1').notifier).run();
      // Caught mid-way: the analysis shows for at least 700 ms, and nothing here needs decoding.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 95));
      }
      await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/customs_analyzing_$scheme.png'));
      // As takeScreenshot does: Flutter checks the painting flags before tear-downs run.
      debugDisableShadows = true;
      await tester.pump(const Duration(seconds: 1));
      await run;
    });

    testWidgets('customs check, $scheme', skip: !screenshotsEnabled, (tester) async {
      final container = await pumpPage(tester, brightness, CustomsSheet(tripId: 'trip-1', onRerun: () {}));
      await runCheck(tester, container, 'trip-1');
      await takeScreenshot(tester, 'customs_full_$scheme');
      await tester.drag(find.byType(ListView), const Offset(0, -640));
      await settleForScreenshot(tester);
      await tester.tap(find.text('Why?').first);
      await takeScreenshot(tester, 'customs_full_more_$scheme');
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await takeScreenshot(tester, 'customs_full_end_$scheme');
    });
  }

  testWidgets('customs cards, large text', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = await pumpPage(tester, Brightness.dark, cardsPage());
    await runCheck(tester, container, 'trip-2');
    await takeScreenshot(tester, 'customs_cards_large_text');
  });

  testWidgets('customs check, large text', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = await pumpPage(tester, Brightness.light, CustomsSheet(tripId: 'trip-1', onRerun: () {}));
    await runCheck(tester, container, 'trip-1');
    await takeScreenshot(tester, 'customs_full_large_text');
  });
}
