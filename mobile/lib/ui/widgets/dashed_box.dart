import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';

/// A box drawn with a dashed outline: a place for something not there yet,
/// like a bag tag to add. With [onTap] it presses in like a button.
class DashedBox extends StatelessWidget {
  const DashedBox({
    super.key,
    required this.child,
    this.onTap,
    this.radius = 20,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// The dashes; faint ink by default.
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final box = CustomPaint(
      painter: _DashPainter(color: color ?? c.ink.withValues(alpha: 0.16), radius: radius),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return box;
    return Pressable(onTap: onTap, scale: 0.98, borderRadius: BorderRadius.circular(radius), semanticLabel: semanticLabel, child: box);
  }
}

/// The dashed "New bag" tile at the end of a grid: a round plus over a
/// label, filling the height it is given.
class AddTile extends StatelessWidget {
  const AddTile({super.key, required this.label, required this.onTap, this.icon = Icons.add_rounded, this.minHeight = 188});

  final String label;
  final VoidCallback onTap;
  final IconData icon;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: DashedBox(
          onTap: onTap,
          radius: 22,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: c.surface2, shape: BoxShape.circle),
                  child: Icon(icon, color: c.text),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: context.t.smallStrong.copyWith(color: c.text2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), Radius.circular(radius));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const dash = 6.0;
    const gap = 5.0;
    for (final ui.PathMetric metric in (Path()..addRRect(rrect)).computeMetrics()) {
      // Whole dashes all the way round, the gaps stretched a little to fit.
      final count = (metric.length / (dash + gap)).floor();
      if (count == 0) continue;
      final step = metric.length / count;
      for (var i = 0; i < count; i++) {
        canvas.drawPath(metric.extractPath(i * step, i * step + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color || old.radius != radius;
}
