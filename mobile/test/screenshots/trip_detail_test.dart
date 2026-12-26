import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/trips/travel_docs.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/utils/baggage_tag.dart';
import 'package:bagtrail/utils/boarding_pass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_scanner.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';
import 'trips_test.dart' show sampleStorage, sampleTrips;

/// Renders a trip's page to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/trip_detail_test.dart
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, AppStorage storage, {String tripId = 'lisbon'}) async {
    usePhoneScreen(tester);
    await pumpApp(tester, location: Routes.trip(tripId), storage: storage, overrides: [...FakeScanner().overrides]);
  }

  for (final brightness in Brightness.values) {
    testWidgets('trip detail, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, sampleStorage(brightness));
      await takeScreenshot(tester, 'trip_detail_${brightness.name}');
    });

    testWidgets('trip detail bags, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, sampleStorage(brightness));
      await settleForScreenshot(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await takeScreenshot(tester, 'trip_detail_bags_${brightness.name}');
    });

    testWidgets('trip detail without bags, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, sampleStorage(brightness, luggages: const []));
      await settleForScreenshot(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await takeScreenshot(tester, 'trip_detail_empty_${brightness.name}');
    });
  }

  testWidgets('trip detail without a route, dark', skip: !screenshotsEnabled, (tester) async {
    await open(tester, sampleStorage(Brightness.dark), tripId: 'oslo');
    await takeScreenshot(tester, 'trip_detail_no_route_dark');
  });

  testWidgets('trip detail at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, sampleStorage(Brightness.light));
    await takeScreenshot(tester, 'trip_detail_large_text_light');
  });

  testWidgets('trip detail bags at a large text size, dark', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, sampleStorage(Brightness.dark));
    await settleForScreenshot(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await takeScreenshot(tester, 'trip_detail_bags_large_text_dark');
  });

  testWidgets('trip not found, dark', skip: !screenshotsEnabled, (tester) async {
    await open(tester, sampleStorage(Brightness.dark, trips: sampleTrips), tripId: 'missing');
    await takeScreenshot(tester, 'trip_not_found_dark');
  });

  testWidgets('bag sheet, dark', skip: !screenshotsEnabled, (tester) async {
    await open(tester, sampleStorage(Brightness.dark));
    await settleForScreenshot(tester);
    await tester.scrollUntilVisible(find.text('Add bag'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add bag'));
    await settleForScreenshot(tester);
    await tester.enterText(find.byType(TextField).first, 'Camera bag');
    await tester.tap(find.bySemanticsLabel('Sky'));
    await takeScreenshot(tester, 'bag_sheet_dark');
  });

  for (final brightness in Brightness.values) {
    testWidgets('travel documents, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 90, 20, 40),
            children: [
              LuggageTag(
                info: parseBaggageTag('0057123456')!,
                destinationCode: 'LIS',
                destinationName: 'Lisbon',
                flightNumber: 'TP1351',
                dateLabel: 'Sat, Oct 17, 2026',
              ),
              const SizedBox(height: 16),
              TagBreakdown(info: parseBaggageTag('0057123456')!),
              const SizedBox(height: 16),
              BoardingPassTicket(bp: parseBoardingPass(iataSampleBoardingPass)!),
            ],
          ),
        ),
      );
      await takeScreenshot(tester, 'travel_docs_${brightness.name}');
    });
  }
}
