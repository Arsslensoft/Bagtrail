import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The tile sizes of a [SplitFlap].
enum FlapSize {
  sm(width: 22, height: 30, font: 16, radius: 6),
  md(width: 26, height: 36, font: 21, radius: 7),
  lg(width: 32, height: 44, font: 26, radius: 8);

  const FlapSize({required this.width, required this.height, required this.font, required this.radius});

  final double width;
  final double height;
  final double font;
  final double radius;
}

/// How long one tile takes to flip in, and the gap before the next starts.
const _flip = Duration(milliseconds: 640);
const _step = Duration(milliseconds: 70);

/// An airport code as departure-board tiles that flip in one by one: each
/// falls forward from edge-on, overshoots a little and settles, in real 3D
/// perspective. A new [code] flips in again. Screen readers hear the code.
///
/// ```dart
/// SplitFlap(code: 'LIS', size: FlapSize.lg, delay: Duration(milliseconds: 200))
/// ```
class SplitFlap extends StatefulWidget {
  const SplitFlap({super.key, required this.code, this.size = FlapSize.md, this.delay = Duration.zero, this.color});

  final String code;
  final FlapSize size;

  /// Waited before the first tile flips in.
  final Duration delay;

  /// The letters' colour; the text colour by default.
  final Color? color;

  @override
  State<SplitFlap> createState() => _SplitFlapState();
}

class _SplitFlapState extends State<SplitFlap> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _started = false;

  Duration get _total => widget.delay + _step * math.max(0, widget.code.length - 1) + _flip;

  void _play({bool fromStart = true}) {
    if (Motion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    _controller.duration = _total;
    _controller.forward(from: fromStart ? 0 : null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(SplitFlap old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) _play();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// How far tile [index] is through its flip, from 0 to 1.
  double _progress(int index) {
    final total = _total.inMicroseconds;
    final start = (widget.delay + _step * index).inMicroseconds / total;
    final end = (widget.delay + _step * index + _flip).inMicroseconds / total;
    return ((_controller.value - start) / (end - start)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.code.split('');
    return Semantics(
      label: widget.code,
      image: true,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, char) in chars.indexed) ...[
              if (i > 0) const SizedBox(width: 3),
              _FlipIn(
                progress: _progress(i),
                child: _Tile(char: char, size: widget.size, color: widget.color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Turns [child] about its horizontal axis as `lo-flap` does: from 92° back,
/// edge-on and unseen, through 14° past upright at 55%, to flat.
class _FlipIn extends StatelessWidget {
  const _FlipIn({required this.progress, required this.child});

  final double progress;
  final Widget child;

  static const _from = -92 * math.pi / 180;
  static const _over = 14 * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    if (progress >= 1) return child;
    final double angle;
    final double opacity;
    if (progress < 0.55) {
      final t = Motion.out.transform(progress / 0.55);
      angle = _from + (_over - _from) * t;
      opacity = t;
    } else {
      final t = Curves.easeOut.transform((progress - 0.55) / 0.45);
      angle = _over * (1 - t);
      opacity = 1;
    }
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform(
        alignment: Alignment.center,
        // A 220px perspective, as the CSS keyframes have.
        transform: Matrix4.identity()
          ..setEntry(3, 2, 1 / 220)
          ..rotateX(angle),
        child: child,
      ),
    );
  }
}

/// One departure-board tile: a lighter top flap over a darker bottom one,
/// split by a hairline, the letter centred across both.
class _Tile extends StatelessWidget {
  const _Tile({required this.char, required this.size, this.color});

  final String char;
  final FlapSize size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final radius = BorderRadius.circular(size.radius);
    final top = c.isDark ? Color.alphaBlend(c.ink.withValues(alpha: 0.03), c.surface2) : c.surface;
    // On light the lower flap is only a shade darker, so the tiles stay crisp rather than heavy.
    final bottom = c.isDark ? c.surface2 : Color.alphaBlend(c.ink.withValues(alpha: 0.045), c.surface);
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, top, bottom, bottom],
          stops: const [0, 0.5, 0.5, 1],
        ),
        border: Border.all(color: c.ink.withValues(alpha: c.isDark ? 0.06 : 0.1)),
        boxShadow: [
          BoxShadow(
            color: c.shadowSoft.withValues(alpha: c.shadowSoft.a * 0.6),
            blurRadius: 6,
            spreadRadius: -3,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            char,
            textHeightBehavior: const TextHeightBehavior(applyHeightToFirstAscent: false, applyHeightToLastDescent: false),
            style: TextStyle(
              fontFamily: monoFont,
              fontSize: size.font,
              fontWeight: FontWeight.w600,
              height: 1,
              color: color ?? c.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          // The split between the two flaps.
          Positioned(
            left: 0,
            right: 0,
            top: size.height / 2 - 0.5,
            child: Container(height: 1, color: c.isDark ? c.bg.withValues(alpha: 0.55) : c.ink.withValues(alpha: 0.07)),
          ),
        ],
      ),
    );
  }
}
