import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// A check mark that draws itself, stroke by stroke, when [checked] turns
/// true, and fades back out when it turns false. For packed items and done
/// states. Shown at once when the phone asks for less motion.
class AnimatedCheck extends StatelessWidget {
  const AnimatedCheck({
    super.key,
    required this.checked,
    this.size = 24,
    this.color,
    this.strokeWidth,
    this.duration = const Duration(milliseconds: 420),
    this.drawIn = true,
  });

  final bool checked;
  final double size;

  /// The stroke; the accent by default.
  final Color? color;

  /// A tenth of [size] by default.
  final double? strokeWidth;
  final Duration duration;

  /// Whether a check that is ticked when it first appears draws itself in
  /// too, rather than showing at once.
  final bool drawIn;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: drawIn ? 0 : null, end: checked ? 1 : 0),
        duration: reduced ? Duration.zero : (checked ? duration : Motion.fast),
        curve: checked ? Motion.out : Curves.easeIn,
        builder: (context, drawn, _) => CustomPaint(
          size: Size.square(size),
          painter: _CheckPainter(drawn: drawn, fading: !checked, color: color ?? context.c.accent, strokeWidth: strokeWidth ?? size / 10),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({required this.drawn, required this.fading, required this.color, required this.strokeWidth});

  final double drawn;
  final bool fading;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (drawn <= 0) return;
    final s = size.width;
    final path = Path()
      ..moveTo(s * 0.2, s * 0.52)
      ..lineTo(s * 0.42, s * 0.73)
      ..lineTo(s * 0.8, s * 0.3);
    final paint = Paint()
      ..color = fading ? color.withValues(alpha: color.a * drawn) : color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (fading) {
      canvas.drawPath(path, paint);
      return;
    }
    final metric = path.computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * drawn), paint);
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.drawn != drawn || old.fading != fading || old.color != color || old.strokeWidth != strokeWidth;
}

/// A round check box for ticking things off, like a packing list item. It
/// fills with [color] and its check draws itself, with a little pop and a
/// haptic tick; a 44px tap target around a 24px box.
class AnimatedCheckbox extends StatelessWidget {
  const AnimatedCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.color,
    this.size = 24,
  });

  final bool value;

  /// Null to show it as it is, without taking taps.
  final ValueChanged<bool>? onChanged;

  /// Names what is ticked, like "Packed T-shirts".
  final String semanticLabel;

  /// The fill when ticked; the accent by default.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fill = color ?? c.accent;
    final ink = ThemeData.estimateBrightnessForColor(fill) == Brightness.dark ? Colors.white : const Color(0xFF0B0D10);
    final enabled = onChanged != null;
    void toggle() {
      if (value) {
        HapticFeedback.selectionClick();
      } else {
        HapticFeedback.lightImpact();
      }
      onChanged!(!value);
    }

    return Semantics(
      container: true,
      checked: value,
      enabled: enabled,
      label: semanticLabel,
      onTap: enabled ? toggle : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? toggle : null,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: value ? 1 : 0),
              duration: Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 360),
              curve: Motion.pop,
              builder: (context, on, check) => Transform.scale(
                // Swells a touch on the way, and settles back to its size.
                scale: 1 + 0.14 * math.sin(math.pi * on.clamp(0.0, 1.0)),
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color.lerp(Colors.transparent, enabled ? fill : c.disabled, on.clamp(0.0, 1.0)),
                    border: Border.all(color: Color.lerp(c.lineStrong, enabled ? fill : c.disabled, on.clamp(0.0, 1.0))!, width: 1.5),
                    boxShadow: on > 0.5 && enabled
                        ? [BoxShadow(color: fill.withValues(alpha: 0.35 * on.clamp(0.0, 1.0)), blurRadius: 12, spreadRadius: -3)]
                        : null,
                  ),
                  child: check,
                ),
              ),
              child: Center(
                child: AnimatedCheck(checked: value, drawIn: false, size: size * 0.8, color: ink, strokeWidth: size * 0.1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
