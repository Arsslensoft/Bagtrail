import 'package:bagtrail/features/found_tag/found_tag_form_sheet.dart';
import 'package:bagtrail/features/found_tag/found_tag_qr_sheet.dart';
import 'package:bagtrail/features/found_tag/found_tag_section.dart';
import 'package:bagtrail/features/found_tag/types.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/found_tag/found_tag_harness.dart';
import '../helpers/screenshots.dart';

/// A bag's "if found" tag: the section on the bag page, the printable tag
/// and the form:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/found_tag_test.dart
void main() {
  setUpAll(loadAppFonts);

  Widget bagPage(Widget child) => AppPage(title: 'Big suitcase', onBack: () {}, children: [const SizedBox(height: 12), child]);

  const section = FoundTagSection(luggageId: 'bag-1');

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('found tag to create, $scheme', skip: !screenshotsEnabled, (tester) async {
      await FoundTagWorld().pump(tester, brightness: brightness, bagPage(section));
      await takeScreenshot(tester, 'found_tag_create_$scheme');
    });

    testWidgets('found tag made, $scheme', skip: !screenshotsEnabled, (tester) async {
      final world = FoundTagWorld()..store.save(sampleTag);
      await world.pump(tester, brightness: brightness, bagPage(section));
      await takeScreenshot(tester, 'found_tag_made_$scheme');
    });

    testWidgets('found tag printable, $scheme', skip: !screenshotsEnabled, (tester) async {
      await FoundTagWorld().pump(
        tester,
        brightness: brightness,
        FoundTagQrSheet(code: foundTagCode(sampleTag), bagName: 'Big suitcase'),
      );
      await takeScreenshot(tester, 'found_tag_qr_$scheme');
    });
  }

  testWidgets('found tag form, dark', skip: !screenshotsEnabled, (tester) async {
    await FoundTagWorld().pump(tester, const FoundTagFormSheet(defaults: FoundTagFields(label: 'Big suitcase')));
    await takeScreenshot(tester, 'found_tag_form_dark');
  });

  testWidgets('found tag, large text', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = FoundTagWorld()..store.save(sampleTag);
    await world.pump(tester, brightness: Brightness.light, bagPage(section));
    await takeScreenshot(tester, 'found_tag_large_text');
  });
}
