import 'dart:async';

import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/utils/beep.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_beeper.dart';

/// Stands in for the camera behind every `BarcodeScanner`, the way
/// `app/src/test/fakeBarcodeScanner.tsx` and `emitScan.ts` did for the
/// Capacitor app. The real scanner widget is on screen, with its
/// viewfinder, hint and controls; only the camera is fake.
///
/// ```dart
/// final scanner = FakeScanner();
/// await pumpScreen(tester, const ScanPage(...), overrides: scanner.overrides);
/// await scanner.emitScan(tester, '5000159407236');            // an EAN-13
/// await scanner.emitScan(tester, payload, format: ScanFormat.qrCode);
/// expect(scanner.beeper.beeps, 2);
/// ```
///
/// - [overrides] swaps the camera and the beep; or use [asOverride] for the
///   camera alone.
/// - [emitScan] hands the scanner on screen a code, as the camera would,
///   and pumps a frame so `onScan` has run when it returns. A scanner
///   ignores the same code for [scanCooldown] after reading it, as on a
///   phone; [emitScan] waits that out first when it is asked for the same
///   code twice in a row, so two calls mean two reads.
/// - [deny] makes the next start fail as if camera permission was refused;
///   [failWith] fails it any other way.
/// - The scan line doesn't sweep (unless [animated]), so `pumpAndSettle` settles.
class FakeScanner {
  FakeScanner({this.animated = false, this.torch = true, this.cameras = 1, FakeBeeper? beeper}) : beeper = beeper ?? FakeBeeper();

  /// Whether the overlay animates as on a phone; for screenshots.
  final bool animated;

  /// Whether the camera has a torch.
  final bool torch;

  /// How many cameras the phone has.
  final int cameras;

  /// Counts the beeps, when installed through [overrides].
  final FakeBeeper beeper;

  /// Every source the scanners on screen made, oldest first.
  final List<FakeScannerSource> sources = [];

  ScannerFailure? _nextFailure;
  String? _lastValue;

  /// The camera for every scanner.
  Override get asOverride => scannerSourceProvider.overrideWithValue(_create);

  /// The camera and the beep.
  List<Override> get overrides => [asOverride, beeperProvider.overrideWithValue(beeper)];

  FakeScannerSource _create(ScannerConfig config) {
    final source = FakeScannerSource._(this, config);
    sources.add(source);
    return source;
  }

  /// The source of the scanner most recently put on screen and not yet gone.
  FakeScannerSource get current {
    final live = sources.where((s) => !s.disposed);
    if (live.isEmpty) throw StateError('No barcode scanner is on screen');
    return live.last;
  }

  /// Whether a scanner is on screen with its camera on.
  bool get isScanning => sources.any((s) => !s.disposed && s.state.value.isLive);

  /// Makes the next start fail as a refused camera permission does.
  void deny() => failWith(const ScannerFailure(ScannerFailureKind.permissionDenied));

  /// Makes the next start fail with [failure].
  void failWith(ScannerFailure failure) => _nextFailure = failure;

  ScannerFailure? _takeFailure() {
    final failure = _nextFailure;
    _nextFailure = null;
    return failure;
  }

  /// Feeds [value] to the scanner on screen, as if the camera had just read
  /// it in [format], then pumps so the scanner has handled it. Pass
  /// [waitOutCooldown] false to send a repeat straight away, as a camera
  /// still pointed at the code does.
  Future<void> emitScan(
    WidgetTester tester,
    String value, {
    ScanFormat format = ScanFormat.ean13,
    Uint8List? snapshot,
    bool waitOutCooldown = true,
  }) async {
    if (waitOutCooldown && value == _lastValue) await tester.pump(scanCooldown);
    _lastValue = value;
    current._emit(ScannedCode(value, format: format, snapshot: snapshot));
    await tester.pump();
  }
}

/// One scanner's fake camera. Starts at once (or fails, when told to), and
/// records what the scanner asked of it.
class FakeScannerSource extends ScannerSource {
  FakeScannerSource._(this._owner, this.config)
    : _state = ValueNotifier(ScannerState(cameraCount: _owner.cameras, torchAvailable: _owner.torch));

  final FakeScanner _owner;

  /// The formats and snapshots the scanner asked for.
  final ScannerConfig config;
  final ValueNotifier<ScannerState> _state;
  final StreamController<ScannedCode> _codes = StreamController.broadcast(sync: true);

  int starts = 0;
  int stops = 0;
  int switches = 0;
  bool disposed = false;

  /// Every value the torch was set to.
  final List<bool> torchCalls = [];

  @override
  ValueListenable<ScannerState> get state => _state;

  @override
  Stream<ScannedCode> get codes => _codes.stream;

  @override
  bool get animated => _owner.animated;

  void _emit(ScannedCode code) {
    if (disposed) throw StateError('That barcode scanner has gone');
    _codes.add(code);
  }

  @override
  Future<void> start() async {
    if (disposed) return;
    starts++;
    final failure = _owner._takeFailure();
    _state.value = failure == null
        ? _state.value.copyWith(phase: ScannerPhase.live)
        : _state.value.copyWith(phase: ScannerPhase.failed, failure: failure);
  }

  @override
  Future<void> stop() async {
    if (disposed) return;
    stops++;
    _state.value = _state.value.copyWith(phase: ScannerPhase.stopped, torchOn: false);
  }

  @override
  Future<void> setTorch(bool on) async {
    torchCalls.add(on);
    if (_state.value.torchAvailable) _state.value = _state.value.copyWith(torchOn: on);
  }

  @override
  Future<void> switchCamera() async => switches++;

  @override
  Widget buildPreview(BuildContext context) => const FakeCameraPreview();

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await _codes.close();
  }
}

/// Where the camera picture would be: a dim scene with a parcel and its
/// barcode label, so screenshots show the overlay over something.
class FakeCameraPreview extends StatelessWidget {
  const FakeCameraPreview({super.key});

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _ScenePainter(), child: SizedBox.expand());
}

class _ScenePainter extends CustomPainter {
  const _ScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF77706A), Color(0xFF4F4A46), Color(0xFF2E2C2C)],
        ).createShader(rect),
    );
    // A cardboard box in the middle, lit from above.
    final box = Rect.fromCenter(center: size.center(Offset(0, -size.height * 0.04)), width: size.width * 0.86, height: size.height * 0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(10)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFB58A5C), Color(0xFF8C6640)],
        ).createShader(box),
    );
    // A white label with a barcode.
    final label = Rect.fromCenter(center: box.center, width: box.width * 0.62, height: box.height * 0.34);
    canvas.drawRRect(RRect.fromRectAndRadius(label, const Radius.circular(6)), Paint()..color = const Color(0xFFEDEBE6));
    final bars = Paint()..color = const Color(0xFF1C1C1C);
    final left = label.left + label.width * 0.1;
    final width = label.width * 0.8;
    const pattern = [
      2,
      1,
      1,
      3,
      1,
      2,
      2,
      1,
      3,
      1,
      1,
      2,
      1,
      1,
      3,
      2,
      1,
      2,
      1,
      3,
      1,
      1,
      2,
      2,
      1,
      3,
      1,
      2,
      1,
      1,
      2,
      1,
      3,
      1,
      2,
      2,
      1,
      1,
      3,
      1,
    ];
    final total = pattern.fold<int>(0, (a, b) => a + b) * 2;
    final unit = width / total;
    var x = left;
    for (final w in pattern) {
      canvas.drawRect(Rect.fromLTWH(x, label.top + label.height * 0.16, w * unit, label.height * 0.6), bars);
      x += (w + (w == 3 ? 1 : 1.5)) * unit;
      if (x > left + width) break;
    }
  }

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => false;
}
