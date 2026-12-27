import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';

/// The barcode symbologies the app reads. [id] is the name the Capacitor
/// app's `BarcodeDetector` gave each one (`ean_13`, `qr_code`, ...), so
/// code ported from it can compare formats the same way.
enum ScanFormat {
  aztec('aztec', 'Aztec'),
  code128('code_128', 'Code 128'),
  code39('code_39', 'Code 39'),
  code93('code_93', 'Code 93'),
  dataMatrix('data_matrix', 'Data Matrix'),
  pdf417('pdf417', 'PDF417'),
  qrCode('qr_code', 'QR'),
  codabar('codabar', 'Codabar'),
  ean13('ean_13', 'EAN-13'),
  ean8('ean_8', 'EAN-8'),
  itf('itf', 'ITF'),
  upcA('upc_a', 'UPC-A'),
  upcE('upc_e', 'UPC-E'),
  unknown('unknown', 'Barcode');

  const ScanFormat(this.id, this.label);

  final String id;

  /// How the badge over the viewfinder names it, like "EAN-13".
  final String label;

  static ScanFormat fromId(String id) => values.firstWhere((f) => f.id == id, orElse: () => unknown);
}

/// What a scanner is pointed at, which decides the formats it looks for.
/// Fewer formats read faster and misread less.
enum ScanMode {
  /// Every format the app knows, as the Capacitor scanner read: the scan
  /// page, where a product's barcode and a bag's QR code both turn up.
  any(ScanFormat.values),

  /// Products: EAN and UPC, plus Code 128 for shop labels.
  product([ScanFormat.ean13, ScanFormat.ean8, ScanFormat.upcA, ScanFormat.upcE, ScanFormat.code128]),

  /// Airline bag tags and claim stubs: the ten-digit tag number as
  /// Interleaved 2 of 5, which some airlines print as Code 128.
  bagTag([ScanFormat.itf, ScanFormat.code128]),

  /// Boarding passes (IATA BCBP): PDF417 on paper, Aztec or QR in phone
  /// wallets, and Data Matrix, which the standard also allows.
  boardingPass([ScanFormat.pdf417, ScanFormat.aztec, ScanFormat.qrCode, ScanFormat.dataMatrix]),

  /// The app's own QR codes: a bag or trip shared from another phone.
  qr([ScanFormat.qrCode]);

  const ScanMode(this.formats);

  final List<ScanFormat> formats;

  /// Wide for one-dimensional codes, square for two-dimensional ones.
  Size get viewfinder => switch (this) {
    ScanMode.qr => const Size(240, 240),
    ScanMode.boardingPass => const Size(290, 210),
    _ => const Size(290, 180),
  };
}

/// A barcode the camera read.
@immutable
class ScannedCode {
  const ScannedCode(this.value, {this.format = ScanFormat.unknown, this.snapshot});

  /// The decoded text.
  final String value;
  final ScanFormat format;

  /// A small JPEG of the frame the code was read in (320px wide), when the
  /// scanner was asked for snapshots and the phone could give one.
  final Uint8List? snapshot;

  @override
  String toString() => 'ScannedCode(${format.id}: $value)';
}

/// Why the camera isn't scanning.
enum ScannerFailureKind { permissionDenied, noCamera, inUse, other }

@immutable
class ScannerFailure {
  const ScannerFailure(this.kind, [this.detail]);

  final ScannerFailureKind kind;

  /// What the platform said, for [ScannerFailureKind.other].
  final String? detail;

  String get message => switch (kind) {
    ScannerFailureKind.permissionDenied => 'Camera permission denied. Allow camera access in Settings and retry.',
    ScannerFailureKind.noCamera => 'No usable camera found. iOS Simulator has limited camera support; use a physical device for scanning.',
    ScannerFailureKind.inUse => 'Camera is currently in use by another app. Close other camera apps and retry.',
    ScannerFailureKind.other => detail?.isNotEmpty == true ? detail! : "The camera couldn't start.",
  };

  @override
  bool operator ==(Object other) => other is ScannerFailure && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);
}

enum ScannerPhase { stopped, starting, live, failed }

/// What the scanner's camera is doing, for the overlay to show.
@immutable
class ScannerState {
  const ScannerState({
    this.phase = ScannerPhase.stopped,
    this.failure,
    this.torchAvailable = false,
    this.torchOn = false,
    this.cameraCount = 1,
  });

  final ScannerPhase phase;

  /// Set when [phase] is [ScannerPhase.failed].
  final ScannerFailure? failure;
  final bool torchAvailable;
  final bool torchOn;

  /// How many cameras the phone has; the switch shows when there are two or more.
  final int cameraCount;

  bool get isLive => phase == ScannerPhase.live;

  /// A copy; the failure is kept only while the phase stays [ScannerPhase.failed].
  ScannerState copyWith({ScannerPhase? phase, ScannerFailure? failure, bool? torchAvailable, bool? torchOn, int? cameraCount}) {
    final next = phase ?? this.phase;
    return ScannerState(
      phase: next,
      failure: next == ScannerPhase.failed ? failure ?? this.failure : null,
      torchAvailable: torchAvailable ?? this.torchAvailable,
      torchOn: torchOn ?? this.torchOn,
      cameraCount: cameraCount ?? this.cameraCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ScannerState &&
      other.phase == phase &&
      other.failure == failure &&
      other.torchAvailable == torchAvailable &&
      other.torchOn == torchOn &&
      other.cameraCount == cameraCount;

  @override
  int get hashCode => Object.hash(phase, failure, torchAvailable, torchOn, cameraCount);
}

/// What a scanner is set up to read.
@immutable
class ScannerConfig {
  const ScannerConfig({required this.formats, this.snapshots = false});

  final List<ScanFormat> formats;

  /// Whether each read comes with a small photo of the frame.
  final bool snapshots;
}

/// The camera behind a [BarcodeScanner]: a live preview and the codes it
/// reads. `BarcodeScanner` makes one through [scannerSourceProvider], starts
/// it while it is on screen and enabled, and stops it otherwise.
///
/// The real one is [MobileScannerSource] (ML Kit on Android, Vision on
/// iOS). Widget tests use `FakeScanner` from `test/fakes/fake_scanner.dart`
/// instead, which needs no camera and lets a test hand the scanner a code.
abstract class ScannerSource {
  ValueListenable<ScannerState> get state;

  /// Every code the camera reads, as often as it reads it; `BarcodeScanner`
  /// drops repeats.
  Stream<ScannedCode> get codes;

  /// Turns the camera on (asking for permission the first time). Failures
  /// are reported through [state], never thrown.
  Future<void> start();

  /// Turns the camera off, freeing it for other apps and screens.
  Future<void> stop();

  Future<void> setTorch(bool on);

  /// Moves to the next camera, when there is more than one.
  Future<void> switchCamera();

  /// The live preview, filling the box it is given.
  Widget buildPreview(BuildContext context);

  /// Whether the scan line sweeps and the permission scene moves. Fakes
  /// turn it off, so `pumpAndSettle` settles while a scanner is on screen.
  bool get animated => true;

  Future<void> dispose();
}

/// Makes the [ScannerSource] each scanner on screen reads from.
///
/// Tests override it:
///
/// ```dart
/// final scanner = FakeScanner();
/// await pumpScreen(tester, const MyScreen(), overrides: scanner.overrides);
/// await scanner.emitScan(tester, '5000159407236');
/// ```
final scannerSourceProvider = Provider<ScannerSource Function(ScannerConfig config)>((ref) => MobileScannerSource.new);

/// How long the same code is ignored after it was last in view, so a barcode
/// held in front of the camera counts once, however long it is held.
const scanCooldown = Duration(seconds: 2);

/// Tells a code still held in view, or gone for less than [scanCooldown], from one scanned again.
class HeldCode {
  String? _value;
  DateTime _seenAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Notes that [value] was seen at [now]. True when it is the code already read.
  bool isHeld(String value, DateTime now) {
    final held = value == _value && now.difference(_seenAt) < scanCooldown;
    _value = value;
    _seenAt = now;
    return held;
  }
}

/// Our formats as `mobile_scanner`'s. Interleaved 2 of 5 is three formats
/// there: iOS's Vision reads a ten-digit bag tag only as `i2of5`, and
/// `itf14` only at fourteen digits; ML Kit reads all three as ITF.
List<BarcodeFormat> mobileScannerFormats(Iterable<ScanFormat> formats) => [
  for (final format in formats.toSet())
    ...switch (format) {
      ScanFormat.aztec => [BarcodeFormat.aztec],
      ScanFormat.code128 => [BarcodeFormat.code128],
      ScanFormat.code39 => [BarcodeFormat.code39],
      ScanFormat.code93 => [BarcodeFormat.code93],
      ScanFormat.dataMatrix => [BarcodeFormat.dataMatrix],
      ScanFormat.pdf417 => [BarcodeFormat.pdf417],
      ScanFormat.qrCode => [BarcodeFormat.qrCode],
      ScanFormat.codabar => [BarcodeFormat.codabar],
      ScanFormat.ean13 => [BarcodeFormat.ean13],
      ScanFormat.ean8 => [BarcodeFormat.ean8],
      ScanFormat.itf => [BarcodeFormat.itf2of5, BarcodeFormat.itf2of5WithChecksum, BarcodeFormat.itf14],
      ScanFormat.upcA => [BarcodeFormat.upcA],
      ScanFormat.upcE => [BarcodeFormat.upcE],
      ScanFormat.unknown => const <BarcodeFormat>[],
    },
];

/// `mobile_scanner`'s format as ours.
ScanFormat scanFormatOf(BarcodeFormat format) => switch (format) {
  BarcodeFormat.aztec => ScanFormat.aztec,
  BarcodeFormat.code128 => ScanFormat.code128,
  BarcodeFormat.code39 => ScanFormat.code39,
  BarcodeFormat.code93 => ScanFormat.code93,
  BarcodeFormat.dataMatrix => ScanFormat.dataMatrix,
  BarcodeFormat.pdf417 => ScanFormat.pdf417,
  BarcodeFormat.qrCode || BarcodeFormat.microQrCode => ScanFormat.qrCode,
  BarcodeFormat.codabar => ScanFormat.codabar,
  BarcodeFormat.ean13 => ScanFormat.ean13,
  BarcodeFormat.ean8 => ScanFormat.ean8,
  BarcodeFormat.itf2of5 || BarcodeFormat.itf2of5WithChecksum || BarcodeFormat.itf14 => ScanFormat.itf,
  BarcodeFormat.upcA => ScanFormat.upcA,
  BarcodeFormat.upcE => ScanFormat.upcE,
  _ => ScanFormat.unknown,
};

/// The failure a `mobile_scanner` error means.
ScannerFailure scannerFailureOf(MobileScannerException error) {
  final detail = error.errorDetails?.message;
  return switch (error.errorCode) {
    MobileScannerErrorCode.permissionDenied => const ScannerFailure(ScannerFailureKind.permissionDenied),
    MobileScannerErrorCode.unsupported => const ScannerFailure(ScannerFailureKind.noCamera),
    _ when RegExp(r'in use|busy|already in use|max.?cameras', caseSensitive: false).hasMatch(detail ?? '') => const ScannerFailure(
      ScannerFailureKind.inUse,
    ),
    _ => ScannerFailure(ScannerFailureKind.other, detail),
  };
}

/// The phone's camera through `mobile_scanner`: ML Kit on Android, Vision on iOS.
class MobileScannerSource extends ScannerSource {
  MobileScannerSource(ScannerConfig config)
    : _config = config,
      _controller = MobileScannerController(
        autoStart: false,
        formats: mobileScannerFormats(config.formats),
        returnImage: config.snapshots,
        detectionSpeed: DetectionSpeed.normal,
        detectionTimeoutMs: 200,
      ) {
    _controller.addListener(_sync);
    _subscription = _controller.barcodes.listen(_onCapture, onError: (Object _) {});
  }

  final ScannerConfig _config;
  final MobileScannerController _controller;
  final ValueNotifier<ScannerState> _state = ValueNotifier(const ScannerState());
  final StreamController<ScannedCode> _codes = StreamController.broadcast();
  late final StreamSubscription<BarcodeCapture> _subscription;
  bool _disposed = false;

  /// The code in view: its repeats are dropped here, so it isn't counted or photographed again and again.
  final HeldCode _held = HeldCode();

  @override
  ValueListenable<ScannerState> get state => _state;

  @override
  Stream<ScannedCode> get codes => _codes.stream;

  void _sync() {
    if (_disposed) return;
    final value = _controller.value;
    final error = value.error;
    final ScannerPhase phase;
    if (error != null) {
      phase = ScannerPhase.failed;
    } else if (value.isRunning) {
      phase = ScannerPhase.live;
    } else if (value.isStarting || _state.value.phase == ScannerPhase.starting) {
      // Still on its way up: `start` marks the source starting before the controller does.
      phase = ScannerPhase.starting;
    } else {
      phase = ScannerPhase.stopped;
    }
    _state.value = ScannerState(
      phase: phase,
      failure: error == null ? null : scannerFailureOf(error),
      torchAvailable: value.torchState != TorchState.unavailable,
      torchOn: value.torchState == TorchState.on,
      cameraCount: value.availableCameras ?? 1,
    );
  }

  Future<void> _onCapture(BarcodeCapture capture) async {
    final barcode = capture.barcodes.where((b) => (b.rawValue ?? '').isNotEmpty).firstOrNull;
    if (barcode == null || _disposed) return;
    final value = barcode.rawValue!;
    if (_held.isHeld(value, DateTime.now())) return;
    final image = capture.image;
    final snapshot = _config.snapshots && image != null ? await scanSnapshot(image) : null;
    if (_disposed) return;
    _codes.add(ScannedCode(value, format: scanFormatOf(barcode.format), snapshot: snapshot));
  }

  @override
  Future<void> start() async {
    if (_disposed) return;
    _state.value = _state.value.copyWith(phase: ScannerPhase.starting);
    try {
      await _controller.start();
    } on MobileScannerException catch (error) {
      if (error.errorCode == MobileScannerErrorCode.controllerAlreadyInitialized ||
          error.errorCode == MobileScannerErrorCode.controllerInitializing) {
        return;
      }
      if (!_disposed) _state.value = ScannerState(phase: ScannerPhase.failed, failure: scannerFailureOf(error));
    } catch (error) {
      if (!_disposed) _state.value = ScannerState(phase: ScannerPhase.failed, failure: ScannerFailure(ScannerFailureKind.other, '$error'));
    }
    _sync();
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    try {
      await _controller.stop();
    } catch (_) {
      // Already stopped.
    }
    if (!_disposed) _state.value = _state.value.copyWith(phase: ScannerPhase.stopped, torchOn: false);
  }

  @override
  Future<void> setTorch(bool on) async {
    if (_disposed || !_state.value.torchAvailable || _state.value.torchOn == on) return;
    try {
      await _controller.toggleTorch();
    } catch (_) {
      // A torch that won't switch just stays as it is.
    }
  }

  @override
  Future<void> switchCamera() async {
    if (_disposed) return;
    try {
      await _controller.switchCamera();
    } catch (_) {
      // Stays on the camera it has.
    }
  }

  @override
  Widget buildPreview(BuildContext context) => MobileScanner(
    controller: _controller,
    fit: BoxFit.cover,
    useAppLifecycleState: false,
    placeholderBuilder: (_) => const ColoredBox(color: Color(0xFF000000)),
    // The overlay explains failures; the preview stays black underneath.
    errorBuilder: (_, _) => const ColoredBox(color: Color(0xFF000000)),
  );

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_sync);
    await _subscription.cancel();
    await _codes.close();
    _state.dispose();
    await _controller.dispose();
  }
}

/// [frame], a JPEG of the whole camera frame, scaled to 320px wide and
/// encoded again, off the UI thread: the photo a scanned product starts with
/// until its real one is found. Null when the frame can't be read.
Future<Uint8List?> scanSnapshot(Uint8List frame, {int maxWidth = 320, int quality = 72}) async {
  try {
    return await Isolate.run(() {
      final decoded = img.decodeImage(frame);
      if (decoded == null) return null;
      final scaled = decoded.width > maxWidth ? img.copyResize(decoded, width: maxWidth) : decoded;
      return img.encodeJpg(scaled, quality: quality);
    });
  } catch (_) {
    return null;
  }
}
