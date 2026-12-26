import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/trip.dart';
import '../theme/app_theme.dart';

/// How long a burst lasts, from the pop to the last piece fading.
const confettiDuration = Duration(milliseconds: 1800);

/// A short burst of confetti over the whole screen, from [origin] (in
/// global coordinates; a third of the way down the middle by default),
/// with a success haptic. For moments like "All packed" or a sealed tag.
/// Only the haptic when the phone asks for less motion.
void celebrate(BuildContext context, {Offset? origin, List<Color>? colors, int pieces = 64}) {
  HapticFeedback.mediumImpact();
  if (Motion.reduced(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final palette = colors ?? confettiColors(context.c);
  final size = MediaQuery.sizeOf(context);
  final from = origin ?? Offset(size.width / 2, size.height / 3);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => IgnorePointer(
      child: _ConfettiLayer(
        origin: from,
        colors: palette,
        pieces: pieces,
        seed: from.hashCode,
        onDone: () {
          entry.remove();
          entry.dispose();
        },
      ),
    ),
  );
  overlay.insert(entry);
}

/// The trip and bag colours and the accent: what the confetti is cut from.
List<Color> confettiColors(AppColors c) => [c.accent, for (final hue in luggageColors) hexColor(hue.hex)];

/// [child] with a burst of confetti from [origin] each time [trigger]
/// changes to a new value (not when first built). Still nothing when the
/// phone asks for less motion.
///
/// ```dart
/// ConfettiBurst(trigger: allPacked ? 'done' : null, child: ProgressRing.count(...))
/// ```
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key, required this.trigger, required this.child, this.origin = Alignment.center, this.pieces = 36});

  final Object? trigger;
  final Widget child;

  /// Where in [child] the pieces fly from.
  final Alignment origin;
  final int pieces;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> {
  int _bursts = 0;

  @override
  void didUpdateWidget(ConfettiBurst old) {
    super.didUpdateWidget(old);
    if (widget.trigger != null && widget.trigger != old.trigger && !Motion.reduced(context)) {
      HapticFeedback.mediumImpact();
      setState(() => _bursts++);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      widget.child,
      if (_bursts > 0)
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) => _ConfettiLayer(
                key: ValueKey(_bursts),
                origin: widget.origin.alongSize(constraints.biggest),
                colors: confettiColors(context.c),
                pieces: widget.pieces,
                seed: _bursts,
                spread: 0.75,
              ),
            ),
          ),
        ),
    ],
  );
}

/// One piece: where it heads, how it turns, and what it looks like.
class _Piece {
  _Piece(math.Random random, this.color, double spread)
    : angle = -math.pi / 2 + (random.nextDouble() * 2 - 1) * math.pi * 0.42 * spread,
      speed = 420 + random.nextDouble() * 520 * spread,
      spin = (random.nextDouble() * 2 - 1) * 9,
      flip = 4 + random.nextDouble() * 9,
      sway = random.nextDouble() * math.pi * 2,
      width = 5 + random.nextDouble() * 5,
      height = 3 + random.nextDouble() * 4,
      round = random.nextDouble() < 0.28,
      delay = random.nextDouble() * 0.06;

  final Color color;
  final double angle;
  final double speed;
  final double spin;
  final double flip;
  final double sway;
  final double width;
  final double height;
  final bool round;

  /// A slight stagger, as a fraction of the burst, so they don't leave as one.
  final double delay;
}

class _ConfettiLayer extends StatefulWidget {
  const _ConfettiLayer({
    super.key,
    required this.origin,
    required this.colors,
    required this.pieces,
    required this.seed,
    this.onDone,
    this.spread = 1,
  });

  final Offset origin;
  final List<Color> colors;
  final int pieces;
  final int seed;
  final VoidCallback? onDone;

  /// How wide and fast the burst is, 1 for the whole screen.
  final double spread;

  @override
  State<_ConfettiLayer> createState() => _ConfettiLayerState();
}

class _ConfettiLayerState extends State<_ConfettiLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: confettiDuration);
  late final List<_Piece> _pieces = () {
    final random = math.Random(widget.seed);
    return [for (var i = 0; i < widget.pieces; i++) _Piece(random, widget.colors[i % widget.colors.length], widget.spread)];
  }();

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(() => widget.onDone?.call());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _ConfettiPainter(animation: _controller, pieces: _pieces, origin: widget.origin),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.animation, required this.pieces, required this.origin}) : super(repaint: animation);

  final Animation<double> animation;
  final List<_Piece> pieces;
  final Offset origin;

  /// Pull down, in px per second squared, and air drag, per second.
  static const _gravity = 900.0;
  static const _drag = 2.6;

  @override
  void paint(Canvas canvas, Size size) {
    final seconds = animation.value * confettiDuration.inMicroseconds / 1e6;
    final paint = Paint();
    for (final piece in pieces) {
      final t = seconds - piece.delay * confettiDuration.inMicroseconds / 1e6;
      if (t <= 0) continue;
      // Thrown out fast, slowed by the air, then drifting down at a terminal speed.
      final decay = (1 - math.exp(-_drag * t)) / _drag;
      final vx = math.cos(piece.angle) * piece.speed;
      final vy = math.sin(piece.angle) * piece.speed;
      final x = origin.dx + vx * decay + math.sin(t * 5 + piece.sway) * 10 * math.min(1, t * 2);
      final y = origin.dy + (vy - _gravity / _drag) * decay + _gravity * t / _drag;
      final life = animation.value;
      final opacity = life < 0.7 ? 1.0 : (1 - (life - 0.7) / 0.3).clamp(0.0, 1.0);
      if (opacity <= 0) continue;
      paint.color = piece.color.withValues(alpha: opacity);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(piece.spin * t);
      // Tumbling: the piece's face turns edge-on and back.
      canvas.scale(1, math.cos(piece.flip * t).abs() * 0.85 + 0.15);
      if (piece.round) {
        canvas.drawCircle(Offset.zero, piece.height * 0.75, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: piece.width, height: piece.height),
            const Radius.circular(1.2),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.pieces != pieces || old.origin != origin;
}
