import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'animated_check.dart';
import 'time_widgets.dart';

/// A ring that fills to [value] (0 to 1) with an ease-out, and from its old
/// value to the new one when it changes, a soft glow at its leading end.
/// Full, it turns the success colour and pops, and [ProgressRing.count]
/// swaps its number for a check mark that draws itself.
///
/// ```dart
/// ProgressRing.count(done: packed, total: items.length, semanticLabel: 'Items packed')
/// ```
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 64,
    this.strokeWidth = 6,
    this.color,
    this.child,
    this.semanticLabel,
    this.semanticValue,
    this.celebrate = true,
  }) : done = null,
       total = null;

  /// The ring with [done] counting up in the middle, over "of [total]".
  const ProgressRing.count({
    super.key,
    required int this.done,
    required int this.total,
    this.size = 72,
    this.strokeWidth = 6,
    this.color,
    this.semanticLabel,
    this.celebrate = true,
  }) : value = total == 0 ? 0 : done / total,
       child = null,
       semanticValue = null;

  final double value;
  final double size;
  final double strokeWidth;

  /// The fill; the accent by default.
  final Color? color;

  /// Shown in the middle.
  final Widget? child;
  final String? semanticLabel;

  /// Read out as the ring's value; a percentage by default.
  final String? semanticValue;

  /// Turns green and pops once full.
  final bool celebrate;

  final int? done;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final full = celebrate && value >= 1 && (total == null || total! > 0);
    final fill = full ? c.success : (color ?? c.accent);
    final reduced = Motion.reduced(context);
    final spoken = semanticValue ?? (total != null ? '$done of $total' : '${(value.clamp(0, 1) * 100).round()}%');

    final middle = child ?? (total != null ? _Count(done: done!, total: total!, size: size, full: full) : null);

    return Semantics(
      container: true,
      label: semanticLabel,
      value: spoken,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: full ? 1 : 0),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 520),
        builder: (context, pop, middle) => Transform.scale(
          // A little bump as it fills: up to 8% bigger, and back.
          scale: 1 + 0.08 * math.sin(pop * math.pi),
          child: middle,
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 900),
          curve: Motion.out,
          builder: (context, shown, middle) => TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: fill),
            duration: Motion.slow,
            builder: (context, ink, _) => CustomPaint(
              size: Size.square(size),
              painter: _RingPainter(value: shown, color: ink ?? fill, track: c.surface3, strokeWidth: strokeWidth),
              child: SizedBox.square(
                dimension: size,
                child: Center(child: middle),
              ),
            ),
          ),
          child: middle,
        ),
      ),
    );
  }
}

/// The count in the middle, or a check once everything is done.
class _Count extends StatelessWidget {
  const _Count({required this.done, required this.total, required this.size, required this.full});

  final int done;
  final int total;
  final double size;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Motion.pop,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween(begin: 0.6, end: 1.0).animate(animation),
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: full
          ? AnimatedCheck(key: const ValueKey('done'), checked: true, size: size * 0.42, color: c.success, strokeWidth: size * 0.06)
          : Column(
              key: const ValueKey('count'),
              mainAxisSize: MainAxisSize.min,
              children: [
                CountUp(
                  value: done,
                  style: t.mono(size: size * 0.3, weight: FontWeight.w600).copyWith(height: 1),
                ),
                const SizedBox(height: 2),
                Text(
                  'of $total',
                  style: t.mono(size: size * 0.14, weight: FontWeight.w500, color: c.text3).copyWith(height: 1),
                ),
              ],
            ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.track, required this.strokeWidth});

  final double value;
  final Color color;
  final Color track;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: centre, radius: radius);
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    if (value <= 0) return;
    final sweep = 2 * math.pi * value;
    const start = -math.pi / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.max(sweep, 0.01),
        colors: [color.withValues(alpha: 0.55), color],
        transform: const GradientRotation(start),
      ).createShader(rect);
    canvas.drawArc(rect, start, sweep, false, paint);

    // A glow at the leading end.
    final head = centre + Offset(math.cos(start + sweep), math.sin(start + sweep)) * radius;
    canvas.drawCircle(
      head,
      strokeWidth * 0.9,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, strokeWidth * 0.8),
    );
    canvas.drawCircle(head, strokeWidth / 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.track != track || old.strokeWidth != strokeWidth;
}
