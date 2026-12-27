import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';
import '../../utils/beep.dart';
import '../settings/appearance.dart';
import 'scanner_overlay.dart';
import 'scanner_source.dart';

export 'scanner_source.dart' show ScanFormat, ScanMode, ScannedCode, scanCooldown;

enum ScannerVariant {
  /// A rounded 4:3 camera box, for a sheet.
  inline,

  /// Fills its parent edge to edge, with the viewfinder centred inside [BarcodeScanner.frameInsets].
  immersive,
}

/// A live camera that reads barcodes: the Capacitor app's `BarcodeScanner`.
///
/// The scene is dimmed around a viewfinder whose corners settle in when
/// the camera goes live; a line sweeps through it while it looks. On a
/// read it beeps, ticks, squeezes its corners in the accent colour and
/// names the code over the viewfinder, then calls [onScan]. The same code
/// is ignored until [scanCooldown] after it was last in view, so a barcode held in
/// front of the camera counts once.
///
/// The camera comes from [scannerSourceProvider]; widget tests swap it for
/// `FakeScanner` (`test/fakes/fake_scanner.dart`) and hand it codes with
/// `emitScan`.
class BarcodeScanner extends ConsumerStatefulWidget {
  const BarcodeScanner({
    super.key,
    required this.onScan,
    this.mode = ScanMode.any,
    this.disabled = false,
    this.variant = ScannerVariant.inline,
    this.hint = 'Point the camera at a barcode to scan it',
    this.frameInsets = EdgeInsets.zero,
    this.snapshots = false,
    this.torch,
    this.onTorchAvailable,
  });

  final void Function(ScannedCode code) onScan;

  /// What the camera looks for: the formats, and the viewfinder's shape.
  final ScanMode mode;

  /// Turns the camera off, for while a dialog or sheet is over the scanner.
  final bool disabled;
  final ScannerVariant variant;
  final String hint;

  /// Immersive only: the part of the scanner the viewfinder is centred in,
  /// clear of the page's own bars and sheets.
  final EdgeInsets frameInsets;

  /// Whether each read comes with a small photo of the frame ([ScannedCode.snapshot]).
  final bool snapshots;

  /// Turns the torch on or off, for a page that draws its own torch button.
  /// Left null, the scanner shows its own when the camera has one.
  final bool? torch;

  /// Told whether the camera has a torch, once it is live.
  final ValueChanged<bool>? onTorchAvailable;

  @override
  ConsumerState<BarcodeScanner> createState() => _BarcodeScannerState();
}

class _BarcodeScannerState extends ConsumerState<BarcodeScanner> with TickerProviderStateMixin, WidgetsBindingObserver {
  late ScannerSource _source;
  StreamSubscription<ScannedCode>? _codes;

  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  late final AnimationController _snap = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  late final AnimationController _badge = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  String? _lastValue;
  Timer? _cooldown;
  Timer? _flashTimer;
  bool _flash = false;
  int _reads = 0;
  String? _label;
  bool _ownTorch = false;
  bool? _torchAvailable;
  bool _foreground = true;

  bool get _wanted => !widget.disabled && _foreground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  void _open() {
    _source = ref.read(scannerSourceProvider)(ScannerConfig(formats: widget.mode.formats, snapshots: widget.snapshots));
    _source.state.addListener(_onState);
    _codes = _source.codes.listen(_onCode);
    // The preview has to be on screen before the camera starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _wanted) unawaited(_source.start());
    });
  }

  /// Lets go of the camera at once; the rest of the teardown finishes in the background.
  void _close() {
    _source.state.removeListener(_onState);
    unawaited(_codes?.cancel());
    _codes = null;
    unawaited(_source.dispose());
  }

  @override
  void didUpdateWidget(BarcodeScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode || oldWidget.snapshots != widget.snapshots) {
      _close();
      _intro.value = 0;
      _open();
      _syncAnimations();
      return;
    }
    if (oldWidget.disabled != widget.disabled) {
      unawaited(_wanted ? _source.start() : _source.stop());
      _syncAnimations();
    }
    if (widget.torch != null && oldWidget.torch != widget.torch) unawaited(_source.setTorch(widget.torch!));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Off while the app is in the background, so other apps can have the camera.
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (widget.disabled) return;
    unawaited(foreground ? _source.start() : _source.stop());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  /// Corners in once the camera is live; the line sweeping while it looks.
  void _syncAnimations() {
    final state = _source.state.value;
    final reduced = Motion.reduced(context);
    if (state.isLive && _intro.value == 0 && !_intro.isAnimating) {
      if (reduced) {
        _intro.value = 1;
      } else {
        unawaited(_intro.forward());
      }
    }
    final sweeping = state.isLive && !widget.disabled && !reduced && _source.animated;
    if (sweeping && !_sweep.isAnimating) unawaited(_sweep.repeat(reverse: true));
    if (!sweeping && (_sweep.isAnimating || _sweep.value != 0.5)) {
      _sweep.stop();
      _sweep.value = 0.5;
    }
  }

  void _onState() {
    if (!mounted) return;
    final state = _source.state.value;
    _syncAnimations();
    if (state.isLive && widget.torch != null && state.torchOn != widget.torch) unawaited(_source.setTorch(widget.torch!));
    if (state.isLive && _torchAvailable != state.torchAvailable) {
      _torchAvailable = state.torchAvailable;
      widget.onTorchAvailable?.call(state.torchAvailable);
    }
    setState(() {});
  }

  void _onCode(ScannedCode code) {
    if (!mounted || widget.disabled || code.value.isEmpty || code.value == _lastValue) return;
    _lastValue = code.value;
    _cooldown?.cancel();
    _cooldown = Timer(scanCooldown, () => _lastValue = null);

    unawaited(ref.read(beeperProvider).playBeep());
    unawaited(HapticFeedback.mediumImpact());
    final text = code.value.length > 18 ? '${code.value.substring(0, 16)}…' : code.value;
    setState(() {
      _reads++;
      _label = '${code.format.label} · $text';
      _flash = true;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _flash = false);
    });
    if (!Motion.reduced(context)) {
      _snap.forward(from: 0);
    }
    _badge.forward(from: 0);
    widget.onScan(code);
  }

  void _retry() => unawaited(_source.start());

  void _toggleTorch() {
    setState(() => _ownTorch = !_ownTorch);
    unawaited(_source.setTorch(_ownTorch));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldown?.cancel();
    _flashTimer?.cancel();
    _intro.dispose();
    _sweep.dispose();
    _snap.dispose();
    _badge.dispose();
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(appearanceProvider.select((a) => a.accent));
    final state = _source.state.value;
    final scanning = state.isLive && !widget.disabled;

    // The camera is dark in either scheme, so what floats over it is drawn in the dark one.
    final camera = Theme(
      data: buildAppTheme(Brightness.dark, accent),
      child: Builder(builder: (context) => _camera(context, state, scanning)),
    );
    if (widget.variant == ScannerVariant.immersive) return camera;

    return LayoutBuilder(
      builder: (context, constraints) {
        // 4:3, unless the sheet gives it less height than that.
        var height = constraints.maxWidth * 3 / 4;
        if (constraints.hasBoundedHeight) height = math.min(height, math.max(120.0, constraints.maxHeight - 32));
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(width: constraints.maxWidth, height: height, child: camera),
            ),
            AnimatedSwitcher(
              duration: Motion.medium,
              child: state.isLive
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        widget.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: context.t.caption,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }

  Widget _camera(BuildContext context, ScannerState state, bool scanning) {
    final immersive = widget.variant == ScannerVariant.immersive;
    final live = state.phase == ScannerPhase.live || (widget.disabled && _intro.value > 0);
    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final region = immersive ? widget.frameInsets.deflateRect(Offset.zero & size) : Offset.zero & size;
          final frame = _frameIn(region, immersive);
          return Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: _source.buildPreview(context)),
              AnimatedOpacity(
                opacity: live ? 1 : 0,
                duration: Motion.medium,
                child: Viewfinder(
                  frame: frame,
                  intro: _intro,
                  sweep: _sweep,
                  snap: _snap,
                  badge: _badge,
                  flash: _flash,
                  scanning: scanning,
                  reads: _reads,
                  badgeLabel: _label,
                ),
              ),
              if (immersive && state.isLive)
                Positioned(
                  left: 16,
                  right: 16,
                  top: frame.bottom + 22,
                  child: _HintRow(hint: widget.hint, controls: _controls(state)),
                ),
              if (!immersive && state.isLive)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Row(mainAxisSize: MainAxisSize.min, children: _controls(state)),
                ),
              if (!state.isLive && !(widget.disabled && live))
                Positioned.fromRect(
                  rect: region,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: Motion.medium,
                      switchInCurve: Motion.out,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(animation), child: child),
                      ),
                      child: state.phase == ScannerPhase.failed
                          ? _FailureCard(
                              key: ValueKey(state.failure),
                              failure: state.failure ?? const ScannerFailure(ScannerFailureKind.other),
                              compact: !immersive,
                              animate: _source.animated,
                              onRetry: _retry,
                            )
                          : const _Starting(),
                    ),
                  ),
                ),
              if (!immersive && widget.disabled && live)
                const ColoredBox(
                  color: Color(0x8C000000),
                  child: Center(child: CircularProgressIndicator(color: Colors.white)),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The viewfinder: the mode's shape, as wide as fits, centred in [region]
  /// (a little above centre when immersive, to leave room for the hint).
  Rect _frameIn(Rect region, bool immersive) {
    if (!immersive) {
      final width = region.width * (widget.mode == ScanMode.qr ? 0.5 : 0.72);
      final height = widget.mode == ScanMode.qr ? width : region.height * 0.46;
      return Rect.fromCenter(center: region.center, width: width, height: math.min(height, region.height * 0.8));
    }
    final shape = widget.mode.viewfinder;
    final width = math.min(shape.width, region.width * 0.76);
    final height = math.min(shape.height * width / shape.width, math.max(80.0, region.height - 120));
    return Rect.fromCenter(center: region.center.translate(0, -24), width: width, height: height);
  }

  List<Widget> _controls(ScannerState state) => [
    if (state.cameraCount > 1)
      GlassButton(icon: Icons.cameraswitch_rounded, label: 'Switch camera', onPressed: () => unawaited(_source.switchCamera())),
    if (widget.torch == null && state.torchAvailable) ...[
      if (state.cameraCount > 1) const SizedBox(width: 10),
      GlassButton(
        icon: _ownTorch ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
        label: 'Torch',
        selected: _ownTorch,
        onPressed: _toggleTorch,
      ),
    ],
  ];
}

class _HintRow extends StatelessWidget {
  const _HintRow({required this.hint, required this.controls});

  final String hint;
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) => Rise(
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            hint,
            textAlign: TextAlign.center,
            style: context.t.small.copyWith(color: Colors.white.withValues(alpha: 0.82), shadows: cameraTextShadow),
          ),
        ),
        if (controls.isNotEmpty) ...[const SizedBox(width: 12), ...controls],
      ],
    ),
  );
}

class _Starting extends StatelessWidget {
  const _Starting();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: context.c.accent)),
      const SizedBox(height: 12),
      Text('Starting camera…', style: context.t.small.copyWith(color: Colors.white.withValues(alpha: 0.75))),
    ],
  );
}

/// Why the camera isn't scanning, with a way to try again. A refused
/// permission gets the camera scene.
class _FailureCard extends StatelessWidget {
  const _FailureCard({super.key, required this.failure, required this.compact, required this.animate, required this.onRetry});

  final ScannerFailure failure;

  /// In the inline box, where there is less room.
  final bool compact;
  final bool animate;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final denied = failure.kind == ScannerFailureKind.permissionDenied;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Semantics(
            liveRegion: true,
            child: FrostedBox(
              color: c.sheet.withValues(alpha: 0.9),
              border: Border.all(color: c.line),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (denied)
                      Illustration(Ill.camera, height: compact ? 96 : 132, animate: animate)
                    else
                      Icon(Icons.camera_alt_outlined, size: 30, color: c.warn),
                    SizedBox(height: denied ? 12 : 8),
                    if (denied) ...[Text('Camera access is off', textAlign: TextAlign.center, style: t.section), const SizedBox(height: 4)],
                    Text(
                      failure.message,
                      textAlign: TextAlign.center,
                      style: t.small.copyWith(color: c.textBody),
                    ),
                    const SizedBox(height: 16),
                    AppButton.secondary(label: 'Retry', icon: Icons.refresh_rounded, onPressed: onRetry),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a full-screen scanner over the current page, and resolves to the
/// first code [validate] accepts, or null when the traveller closes it.
///
/// [validate] returns a message for a code that isn't what was asked for
/// ("That isn't a boarding pass"); it is shown and scanning goes on.
Future<ScannedCode?> scanBarcode(
  BuildContext context, {
  required String title,
  ScanMode mode = ScanMode.any,
  String? subtitle,
  String hint = 'Point the camera at a barcode to scan it',
  String? Function(ScannedCode code)? validate,
}) => Navigator.of(context).push<ScannedCode>(
  PageRouteBuilder<ScannedCode>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, _, _) => ScannerPage(title: title, subtitle: subtitle, mode: mode, hint: hint, validate: validate),
    transitionsBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Motion.out),
      child: ScaleTransition(
        scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Motion.out)),
        child: child,
      ),
    ),
  ),
);

/// The full-screen scanner [scanBarcode] opens: the camera edge to edge, a
/// close button, the title, and the torch when the camera has one.
class ScannerPage extends StatefulWidget {
  const ScannerPage({
    super.key,
    required this.title,
    this.subtitle,
    this.mode = ScanMode.any,
    this.hint = 'Point the camera at a barcode to scan it',
    this.validate,
  });

  final String title;
  final String? subtitle;
  final ScanMode mode;
  final String hint;
  final String? Function(ScannedCode code)? validate;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  bool _torch = false;
  bool _hasTorch = false;
  bool _done = false;
  String? _problem;
  int _problems = 0;
  Timer? _problemTimer;
  Timer? _closeTimer;

  void _onScan(ScannedCode code) {
    if (_done) return;
    final problem = widget.validate?.call(code);
    if (problem != null) {
      _problemTimer?.cancel();
      setState(() {
        _problem = problem;
        _problems++;
      });
      _problemTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _problem = null);
      });
      return;
    }
    _done = true;
    // Long enough to see the read land, unless motion is reduced.
    _closeTimer = Timer(Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 450), () {
      if (mounted) Navigator.of(context).pop(code);
    });
  }

  @override
  void dispose() {
    _problemTimer?.cancel();
    _closeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final t = context.t;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            BarcodeScanner(
              variant: ScannerVariant.immersive,
              mode: widget.mode,
              hint: widget.hint,
              disabled: _done,
              torch: _torch,
              onTorchAvailable: (available) => setState(() => _hasTorch = available),
              frameInsets: EdgeInsets.only(top: padding.top + 150, bottom: padding.bottom + 96),
              onScan: _onScan,
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: padding.top + 190,
              child: IgnorePointer(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xB3000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: padding.top + 16,
              child: Column(
                children: [
                  Row(
                    children: [
                      GlassButton(icon: Icons.close_rounded, label: 'Close scanner', onPressed: () => Navigator.of(context).maybePop()),
                      const Spacer(),
                      AnimatedSwitcher(
                        duration: Motion.medium,
                        child: _hasTorch
                            ? GlassButton(
                                icon: _torch ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                                label: 'Torch',
                                selected: _torch,
                                onPressed: () => setState(() => _torch = !_torch),
                              )
                            : const SizedBox(width: 44, height: 44),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Rise(
                    child: Semantics(
                      header: true,
                      child: Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: t.headline.copyWith(color: Colors.white, shadows: cameraTextShadow),
                      ),
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 4),
                    Rise(
                      index: 1,
                      child: Text(
                        widget.subtitle!,
                        textAlign: TextAlign.center,
                        style: t.small.copyWith(color: Colors.white.withValues(alpha: 0.84), shadows: cameraTextShadow),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: padding.bottom + 28,
              child: AnimatedSwitcher(
                duration: Motion.medium,
                switchInCurve: Motion.out,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: _problem == null
                    ? const SizedBox(height: 44)
                    : Center(
                        key: ValueKey(_problems),
                        child: Semantics(
                          liveRegion: true,
                          child: FrostedBox(
                            radius: 18,
                            color: context.c.sheet.withValues(alpha: 0.88),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              child: Text(
                                _problem!,
                                textAlign: TextAlign.center,
                                style: t.smallStrong.copyWith(color: context.c.danger),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
