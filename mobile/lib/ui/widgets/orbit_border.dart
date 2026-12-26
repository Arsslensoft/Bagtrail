import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A card whose rim has a streak of light orbiting slowly around it, for
/// the one card on a page that is "thinking", like the customs check. Dim
/// while not [active]; still when the phone asks for less motion.
///
/// It never settles while active: in widget tests, pump a duration rather
/// than `pumpAndSettle`, or turn animations off.
class OrbitBorder extends StatefulWidget {
  const OrbitBorder({
    super.key,
    required this.child,
    this.active = true,
    this.radius = 24,
    this.color,
    this.padding = const EdgeInsets.all(16),
    this.period = const Duration(milliseconds: 4500),
  });

  final Widget child;
  final bool active;
  final double radius;

  /// The streak; the accent by default.
  final Color? color;
  final EdgeInsetsGeometry padding;

  /// One orbit.
  final Duration period;

  @override
  State<OrbitBorder> createState() => _OrbitBorderState();
}

class _OrbitBorderState extends State<OrbitBorder> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(OrbitBorder old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && !Motion.reduced(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return CustomPaint(
      foregroundPainter: _OrbitPainter(
        animation: _controller,
        color: widget.color ?? c.accent,
        line: c.line,
        radius: widget.radius,
        strength: widget.active ? 0.9 : 0.25,
      ),
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(widget.radius)),
        child: widget.child,
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.animation, required this.color, required this.line, required this.radius, required this.strength})
    : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final Color line;
  final double radius;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), Radius.circular(radius - 0.75));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // The `conic-gradient(transparent 0 62%, accent 78%, transparent 92%)` of the Capacitor app, turning.
    final shader = SweepGradient(
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: 0),
        color.withValues(alpha: strength),
        color.withValues(alpha: 0),
      ],
      stops: const [0, 0.62, 0.78, 0.92],
      transform: GradientRotation(animation.value * 2 * math.pi),
    ).createShader(Offset.zero & size);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_OrbitPainter old) => old.color != color || old.line != line || old.radius != radius || old.strength != strength;
}
