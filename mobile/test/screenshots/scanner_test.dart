import 'package:bagtrail/features/scan/barcode_scanner.dart';
import 'package:bagtrail/features/tag_guard/camera/camera_capture.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_camera.dart';
import '../fakes/fake_scanner.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// The scanner's overlay and the evidence camera, over a stand-in for the
/// camera picture:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/scanner_test.dart
void main() {
  setUpAll(loadAppFonts);

  Future<void> shoot(WidgetTester tester, String name) =>
      expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/$name.png'));

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('scanner page, $scheme', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final scanner = FakeScanner(animated: true);
      await pumpScreen(
        tester,
        brightness: brightness,
        const ScannerPage(
          title: 'Scan boarding pass',
          subtitle: 'Hold the barcode on the pass or in your wallet inside the frame',
          mode: ScanMode.boardingPass,
        ),
        overrides: scanner.overrides,
      );
      await settleForScreenshot(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(tester, 'scanner_page_$scheme');
    });

    testWidgets('scanner reading a code, $scheme', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final scanner = FakeScanner(animated: true);
      await pumpScreen(
        tester,
        brightness: brightness,
        Scaffold(
          body: BarcodeScanner(
            variant: ScannerVariant.immersive,
            hint: "Point at a barcode or a bag's QR code",
            frameInsets: const EdgeInsets.only(top: 140, bottom: 300),
            onScan: (_) {},
          ),
        ),
        overrides: scanner.overrides,
      );
      await settleForScreenshot(tester);
      await scanner.emitScan(tester, '3017620422003');
      await tester.pump(const Duration(milliseconds: 260));
      await shoot(tester, 'scanner_read_$scheme');
    });

    testWidgets('scanner without camera access, $scheme', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final scanner = FakeScanner(animated: true)..deny();
      await pumpScreen(
        tester,
        brightness: brightness,
        const ScannerPage(title: 'Scan baggage tag', subtitle: "Aim at the barcode on the airline's bag sticker", mode: ScanMode.bagTag),
        overrides: scanner.overrides,
      );
      await takeScreenshot(tester, 'scanner_denied_$scheme');
    });

    testWidgets('scanner in a sheet, $scheme', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final scanner = FakeScanner(animated: true, cameras: 2);
      await pumpScreen(
        tester,
        brightness: brightness,
        AppSheet(
          title: 'Scan baggage tag',
          subtitle: "Aim at the barcode on the airline's bag sticker",
          icon: Icons.qr_code_scanner_rounded,
          actions: [AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () {})],
          children: [
            const SizedBox(height: 20),
            BarcodeScanner(mode: ScanMode.bagTag, onScan: (_) {}),
          ],
        ),
        overrides: scanner.overrides,
      );
      await settleForScreenshot(tester);
      await scanner.emitScan(tester, '0220654321', format: ScanFormat.itf);
      await tester.pump(const Duration(milliseconds: 260));
      await shoot(tester, 'scanner_sheet_$scheme');
    });
  }

  testWidgets('camera, photo', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    final camera = FakeCamera();
    await pumpScreen(
      tester,
      CameraCapture(
        open: true,
        onClose: () {},
        mode: CameraMode.photo,
        title: 'Big suitcase · Scale',
        hint: 'Your bag on the scale, with the weight readable. Keep people out of the frame.',
        stayOpen: true,
        onCapture: (_) {},
        toolbar: const _ShotChips(selected: 'Scale'),
        child: const Scaffold(),
      ),
      overrides: [camera.asOverride],
    );
    await takeScreenshot(tester, 'camera_photo');
  });

  testWidgets('camera, recording', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    final camera = FakeCamera();
    await pumpScreen(
      tester,
      CameraCapture(
        open: true,
        onClose: () {},
        mode: CameraMode.video,
        title: 'Big suitcase · Video',
        hint: 'Up to 20 seconds of your bag alone: turn it around and end on the seal. Keep people out of the frame.',
        onCapture: (_) {},
        toolbar: const _ShotChips(selected: 'Video'),
        child: const Scaffold(),
      ),
      overrides: [camera.asOverride],
    );
    await settleForScreenshot(tester);
    await tester.tap(find.bySemanticsLabel('Start recording'));
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shoot(tester, 'camera_recording');
  });

  testWidgets('camera, no access', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    final camera = FakeCamera()..deny();
    await pumpScreen(
      tester,
      CameraCapture(
        open: true,
        onClose: () {},
        mode: CameraMode.photo,
        title: 'Big suitcase · Seal',
        hint: 'The seal on the zips, with its number readable. Keep people out of the frame.',
        onCapture: (_) {},
        child: const Scaffold(),
      ),
      overrides: [camera.asOverride],
    );
    await takeScreenshot(tester, 'camera_denied');
  });
}

/// Stand-ins for the wizard's bag and shot chips.
class _ShotChips extends StatelessWidget {
  const _ShotChips({required this.selected});

  final String selected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    alignment: WrapAlignment.center,
    children: [
      for (final shot in ['Bag', 'Scale', 'Tag', 'Video'])
        ChoiceChip(
          label: Text(shot),
          selected: shot == selected,
          avatar: shot == 'Bag' ? const Icon(Icons.check_rounded, size: 16) : null,
          onSelected: (_) {},
        ),
    ],
  );
}
