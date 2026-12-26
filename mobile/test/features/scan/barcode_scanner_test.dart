import 'package:bagtrail/features/scan/barcode_scanner.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/test_app.dart';

const _nutella = '3017620422003';

class _Host extends StatefulWidget {
  const _Host({required this.reads, this.mode = ScanMode.any, this.variant = ScannerVariant.immersive, this.torch, this.onTorchAvailable});

  final List<ScannedCode> reads;
  final ScanMode mode;
  final ScannerVariant variant;
  final bool? torch;
  final ValueChanged<bool>? onTorchAvailable;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool disabled = false;
  bool shown = true;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextButton(onPressed: () => setState(() => disabled = !disabled), child: const Text('Pause')),
        TextButton(onPressed: () => setState(() => shown = !shown), child: const Text('Hide')),
        Expanded(
          child: shown
              ? BarcodeScanner(
                  mode: widget.mode,
                  variant: widget.variant,
                  disabled: disabled,
                  torch: widget.torch,
                  onTorchAvailable: widget.onTorchAvailable,
                  onScan: widget.reads.add,
                )
              : const SizedBox(),
        ),
      ],
    ),
  );
}

void main() {
  late FakeScanner scanner;
  late List<ScannedCode> reads;

  setUp(() {
    scanner = FakeScanner();
    reads = [];
  });

  Future<void> pumpScanner(
    WidgetTester tester, {
    ScanMode mode = ScanMode.any,
    ScannerVariant variant = ScannerVariant.immersive,
    bool? torch,
    ValueChanged<bool>? onTorchAvailable,
  }) async {
    await pumpScreen(
      tester,
      _Host(reads: reads, mode: mode, variant: variant, torch: torch, onTorchAvailable: onTorchAvailable),
      overrides: scanner.overrides,
    );
    await tester.pumpAndSettle();
  }

  group('BarcodeScanner', () {
    testWidgets('reads a code: beeps, names it over the viewfinder and calls onScan', (tester) async {
      await pumpScanner(tester);
      expect(scanner.isScanning, isTrue);
      expect(find.text('Point the camera at a barcode to scan it'), findsOneWidget);

      await scanner.emitScan(tester, _nutella);

      expect(reads.map((r) => r.value), [_nutella]);
      expect(reads.single.format, ScanFormat.ean13);
      expect(scanner.beeper.beeps, 1);
      expect(find.text('EAN-13 · $_nutella'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('shortens a long code in the badge', (tester) async {
      await pumpScanner(tester);

      await scanner.emitScan(tester, 'M1DESMARAIS/LUC       EABC123 YULFRAAC 0834 326J001A0025 100', format: ScanFormat.pdf417);

      expect(find.text('PDF417 · M1DESMARAIS/LUC …'), findsOneWidget);
      expect(reads.single.value, 'M1DESMARAIS/LUC       EABC123 YULFRAAC 0834 326J001A0025 100');
    });

    testWidgets('ignores the same code until the cooldown has passed', (tester) async {
      await pumpScanner(tester);

      await scanner.emitScan(tester, _nutella);
      await scanner.emitScan(tester, _nutella, waitOutCooldown: false);
      await tester.pump(const Duration(seconds: 1));
      await scanner.emitScan(tester, _nutella, waitOutCooldown: false);
      expect(reads, hasLength(1));
      expect(scanner.beeper.beeps, 1);

      await tester.pump(scanCooldown);
      await scanner.emitScan(tester, _nutella, waitOutCooldown: false);
      expect(reads, hasLength(2));
    });

    testWidgets('reads another code at once', (tester) async {
      await pumpScanner(tester);

      await scanner.emitScan(tester, _nutella);
      await scanner.emitScan(tester, '5449000000996');
      await scanner.emitScan(tester, _nutella, waitOutCooldown: false);

      expect(reads.map((r) => r.value), [_nutella, '5449000000996', _nutella]);
    });

    testWidgets('waits out the cooldown itself when emitScan sends a code twice', (tester) async {
      await pumpScanner(tester);

      await scanner.emitScan(tester, _nutella);
      await scanner.emitScan(tester, _nutella);

      expect(reads, hasLength(2));
    });

    testWidgets('asks the camera for the formats of its mode', (tester) async {
      await pumpScanner(tester, mode: ScanMode.boardingPass);
      expect(scanner.current.config.formats, [ScanFormat.pdf417, ScanFormat.aztec, ScanFormat.qrCode, ScanFormat.dataMatrix]);
      expect(scanner.current.config.snapshots, isFalse);
    });

    testWidgets('reads every format when asked for anything, as the Capacitor scanner did', (tester) async {
      await pumpScanner(tester);
      expect(scanner.current.config.formats, ScanFormat.values);
    });

    testWidgets('turns the camera off while disabled, ignores codes, and turns it back on after', (tester) async {
      await pumpScanner(tester);
      final source = scanner.current;

      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(source.stops, 1);
      expect(scanner.isScanning, isFalse);
      await scanner.emitScan(tester, _nutella);
      expect(reads, isEmpty);

      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(source.starts, 2);
      expect(scanner.isScanning, isTrue);
      await scanner.emitScan(tester, _nutella);
      expect(reads, hasLength(1));
    });

    testWidgets('turns the camera off when it goes away', (tester) async {
      await pumpScanner(tester);
      final source = scanner.current;

      await tester.tap(find.text('Hide'));
      await tester.pump();

      expect(source.disposed, isTrue);
      expect(scanner.isScanning, isFalse);
    });

    testWidgets('turns the camera off while the app is in the background', (tester) async {
      await pumpScanner(tester);
      final source = scanner.current;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(source.stops, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(source.starts, 2);
      expect(scanner.isScanning, isTrue);
    });

    testWidgets('explains a refused permission and tries again on Retry', (tester) async {
      scanner.deny();
      await pumpScanner(tester);

      expect(find.text('Camera access is off'), findsOneWidget);
      expect(find.text('Camera permission denied. Allow camera access in Settings and retry.'), findsOneWidget);
      expect(find.text('Point the camera at a barcode to scan it'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(scanner.current.starts, 2);
      expect(find.text('Camera access is off'), findsNothing);
      expect(find.text('Point the camera at a barcode to scan it'), findsOneWidget);
    });

    testWidgets('says when the camera is in use by another app', (tester) async {
      scanner.failWith(const ScannerFailure(ScannerFailureKind.inUse));
      await pumpScanner(tester, variant: ScannerVariant.inline);

      expect(find.text('Camera is currently in use by another app. Close other camera apps and retry.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('switches the torch from its own button', (tester) async {
      await pumpScanner(tester);

      await tester.tap(find.byTooltip('Torch'));
      await tester.pump();
      expect(scanner.current.torchCalls, [true]);

      await tester.tap(find.byTooltip('Torch'));
      await tester.pump();
      expect(scanner.current.torchCalls, [true, false]);
    });

    testWidgets("follows the page's torch, and says whether there is one", (tester) async {
      final available = <bool>[];
      await pumpScanner(tester, torch: true, onTorchAvailable: available.add);

      expect(available, [true]);
      expect(scanner.current.torchCalls, [true]);
      // The page draws its own torch button.
      expect(find.byTooltip('Torch'), findsNothing);
    });

    testWidgets('has no torch button when the camera has no torch', (tester) async {
      scanner = FakeScanner(torch: false);
      await pumpScanner(tester);
      expect(find.byTooltip('Torch'), findsNothing);
    });

    testWidgets('offers the camera switch on a phone with two cameras', (tester) async {
      scanner = FakeScanner(cameras: 2);
      await pumpScanner(tester, variant: ScannerVariant.inline);

      await tester.tap(find.byTooltip('Switch camera'));
      await tester.pump();

      expect(scanner.current.switches, 1);
    });

    testWidgets('has no camera switch with one camera', (tester) async {
      await pumpScanner(tester);
      expect(find.byTooltip('Switch camera'), findsNothing);
    });

    testWidgets('shows the hint under the box when inline', (tester) async {
      await pumpScanner(tester, variant: ScannerVariant.inline);
      expect(find.text('Point the camera at a barcode to scan it'), findsOneWidget);
      await scanner.emitScan(tester, '0220654321', format: ScanFormat.itf);
      expect(find.text('ITF · 0220654321'), findsOneWidget);
    });
  });

  group('scanBarcode', () {
    /// A page with a "Scan" button that opens the scanner; what it resolves to lands in [results].
    Future<void> openScanner(WidgetTester tester, List<ScannedCode?> results, {String? Function(ScannedCode code)? validate}) async {
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => results.add(
                  await scanBarcode(
                    context,
                    title: 'Scan boarding pass',
                    subtitle: 'Paper or phone wallet both work',
                    mode: ScanMode.boardingPass,
                    validate: validate,
                  ),
                ),
                child: const Text('Scan'),
              ),
            ),
          ),
        ),
        overrides: scanner.overrides,
      );
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Scan boarding pass'), findsOneWidget);
      expect(find.text('Paper or phone wallet both work'), findsOneWidget);
    }

    testWidgets('resolves to the first code it accepts, and says why it skips the others', (tester) async {
      final results = <ScannedCode?>[];
      await openScanner(tester, results, validate: (code) => code.value.startsWith('M1') ? null : "That isn't a boarding pass");
      expect(scanner.current.config.formats, ScanMode.boardingPass.formats);

      await scanner.emitScan(tester, 'https://example.com', format: ScanFormat.qrCode);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text("That isn't a boarding pass"), findsOneWidget);
      expect(results, isEmpty);

      await scanner.emitScan(tester, 'M1DESMARAIS/LUC', format: ScanFormat.aztec);
      await tester.pumpAndSettle();

      expect(results.single?.value, 'M1DESMARAIS/LUC');
      expect(results.single?.format, ScanFormat.aztec);
      expect(find.text('Scan boarding pass'), findsNothing);
      expect(scanner.isScanning, isFalse);
    });

    testWidgets('resolves to null when closed', (tester) async {
      final results = <ScannedCode?>[];
      await openScanner(tester, results);

      await tester.tap(find.byTooltip('Close scanner'));
      await tester.pumpAndSettle();

      expect(results, [null]);
      expect(find.text('Scan boarding pass'), findsNothing);
      expect(scanner.sources.every((s) => s.disposed), isTrue);
    });

    testWidgets('shows the torch once the camera has one', (tester) async {
      await openScanner(tester, []);

      await tester.tap(find.byTooltip('Torch'));
      await tester.pump();

      expect(scanner.current.torchCalls.last, isTrue);
    });
  });
}
