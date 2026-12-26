import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The `lo-wobble` settle: a springy curve that overshoots and comes back.
const _wobbleCurve = Cubic(.3, 1.4, .5, 1);
const _wobbleDuration = Duration(milliseconds: 1100);

/// The suitcase drawing, tinted with a bag's colour. The pale bag colours
/// read as ink on dark; on light they're darkened until they do.
/// Decorative, so screen readers skip it.
///
/// With [wobble], it settles in with a small spring wobble after [delay],
/// as if just set down, and wobbles again when its colour changes.
class BagGlyph extends StatefulWidget {
  const BagGlyph({super.key, required this.color, this.size = 56, this.wobble = false, this.delay = Duration.zero});

  /// The bag's colour.
  final Color color;

  /// The width; the height is 68/64 of it.
  final double size;
  final bool wobble;
  final Duration delay;

  @override
  State<BagGlyph> createState() => _BagGlyphState();
}

class _BagGlyphState extends State<BagGlyph> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, value: 1);
  bool _started = false;

  void _wobble() {
    if (!widget.wobble || Motion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    _controller.duration = widget.delay + _wobbleDuration;
    _controller.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _wobble();
  }

  @override
  void didUpdateWidget(BagGlyph old) {
    super.didUpdateWidget(old);
    if (old.color != widget.color && widget.wobble) _wobble();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = context.c.hueInk(widget.color);
    final painter = CustomPaint(
      size: Size(widget.size, widget.size * 68 / 64),
      painter: _BagPainter(color: widget.color, ink: ink, dark: context.c.isDark),
    );
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        child: painter,
        builder: (context, child) {
          final total = _controller.duration ?? _wobbleDuration;
          final wait = widget.delay.inMicroseconds / total.inMicroseconds;
          final t = _controller.value <= wait ? 0.0 : _wobbleCurve.transform(((_controller.value - wait) / (1 - wait)).clamp(0.0, 1.0));
          if (t >= 1) return child!;
          // From tipped back and dropped 4px, onto its wheels.
          return Transform.translate(
            offset: Offset(0, 4 * (1 - t) * widget.size / 64),
            child: Transform.rotate(angle: -0.157 * (1 - t), alignment: Alignment.bottomCenter, child: child),
          );
        },
      ),
    );
  }
}

class _BagPainter extends CustomPainter {
  _BagPainter({required this.color, required this.ink, required this.dark});

  final Color color;
  final Color ink;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64, size.height / 68);
    Paint stroke(double width, {double opacity = 1}) => Paint()
      ..color = ink.withValues(alpha: ink.a * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // The handle.
    final handle = Path()
      ..moveTo(24, 14)
      ..lineTo(24, 9)
      ..arcToPoint(const Offset(28, 5), radius: const Radius.circular(4))
      ..lineTo(36, 5)
      ..arcToPoint(const Offset(40, 9), radius: const Radius.circular(4))
      ..lineTo(40, 14);
    canvas.drawPath(handle, stroke(3.5));

    // The body, tinted, with a soft sheen across its top.
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(10, 14, 44, 44), const Radius.circular(10));
    canvas.drawRRect(body, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.1 : 0.35),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.6],
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(body, stroke(2.5));

    // The two ribs.
    final ribs = stroke(2.5, opacity: 0.55);
    canvas.drawLine(const Offset(24, 22), const Offset(24, 50), ribs);
    canvas.drawLine(const Offset(40, 22), const Offset(40, 50), ribs);

    // The wheels.
    final wheel = Paint()..color = ink;
    canvas.drawCircle(const Offset(20, 63), 3.5, wheel);
    canvas.drawCircle(const Offset(44, 63), 3.5, wheel);
  }

  @override
  bool shouldRepaint(_BagPainter old) => old.color != color || old.ink != ink || old.dark != dark;
}
