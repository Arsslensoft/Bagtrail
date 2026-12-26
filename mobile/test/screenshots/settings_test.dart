import 'package:bagtrail/features/settings/settings_page.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';
import 'trips_test.dart' show sampleStorage;

/// Renders settings to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/settings_test.dart
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, Brightness brightness) async {
    usePhoneScreen(tester);
    await pumpApp(
      tester,
      location: Routes.settings,
      storage: sampleStorage(brightness),
      overrides: [appVersionProvider.overrideWith((ref) async => '2.0.0 (118)')],
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('settings, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, brightness);
      await takeScreenshot(tester, 'settings_${brightness.name}');
    });

    testWidgets('settings lower down, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, brightness);
      await settleForScreenshot(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await takeScreenshot(tester, 'settings_bottom_${brightness.name}');
    });

    testWidgets('delete all data, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, brightness);
      await settleForScreenshot(tester);
      await tester.scrollUntilVisible(find.text('Delete all data'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete all data'));
      await takeScreenshot(tester, 'settings_delete_${brightness.name}');
    });
  }

  testWidgets('settings at a large text size, dark', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, Brightness.dark);
    await takeScreenshot(tester, 'settings_large_text_dark');
  });
}
