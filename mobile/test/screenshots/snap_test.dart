import 'package:bagtrail/features/snap_to_add/recognizer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_camera.dart';
import '../fakes/fake_recognizer.dart';
import '../helpers/screenshots.dart';
import 'bag_test.dart' show openBagApp, sampleBagStorage, samplePhoto, tapCentred;

/// Renders snap to add to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/snap_test.dart
void main() {
  setUpAll(loadAppFonts);

  final sunglasses = samplePhoto(backdrop: 0xF1E3D3, item: 0x1F2329, size: 480);
  FakeRecognizer recognizer() =>
      FakeRecognizer([const Suggestion('Sunglasses', 0.87), const Suggestion('Glasses', 0.08), const Suggestion('Watch', 0.03)]);

  Future<void> openSnap(WidgetTester tester, Brightness brightness, {FakeRecognizer? model}) async {
    await openBagApp(
      tester,
      await sampleBagStorage(brightness),
      camera: FakeCamera(photo: sunglasses),
      recognizer: model ?? recognizer(),
    );
    await tester.tap(find.byTooltip('Snap to add'));
    await settleForScreenshot(tester);
  }

  Future<void> takePhoto(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Take a photo of the item'));
    await settleForScreenshot(tester);
    await emitCapture(tester, bytes: sunglasses, mimeType: 'image/png');
    await settleForScreenshot(tester);
  }

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('snap to add, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openSnap(tester, brightness);
      await takeScreenshot(tester, 'snap_$scheme');
    });

    testWidgets('snap to add suggestions, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openSnap(tester, brightness);
      await takePhoto(tester);
      await takeScreenshot(tester, 'snap_suggestions_$scheme');
    });
  }

  testWidgets('snap to add camera, dark', skip: !screenshotsEnabled, (tester) async {
    await openSnap(tester, Brightness.dark);
    await tester.tap(find.bySemanticsLabel('Take a photo of the item'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'snap_camera_dark');
  });

  testWidgets('snap to add, item added, dark', skip: !screenshotsEnabled, (tester) async {
    await openSnap(tester, Brightness.dark);
    await takePhoto(tester);
    await tapCentred(tester, find.text('Add Sunglasses'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'snap_added_dark');
  });

  testWidgets('snap to add, not recognised, light', skip: !screenshotsEnabled, (tester) async {
    await openSnap(tester, Brightness.light, model: FakeRecognizer()..error = Exception('no model'));
    await takePhoto(tester);
    await takeScreenshot(tester, 'snap_failed_light');
  });

  testWidgets('snap to add at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openSnap(tester, Brightness.light);
    await takePhoto(tester);
    await takeScreenshot(tester, 'snap_large_text_light');
  });
}
