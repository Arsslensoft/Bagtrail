import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The boarding pass tear line: a dashed rule with a half-circle notch cut
/// into each side, as if the card were punched there.
///
/// Put it in a card that clips its content, like [AppCard] with no padding
/// on the sides, or pass the card's side padding as [bleed] so the notches
/// reach its edges. [cutColor] is the colour behind the card (the page by
/// default), which the notches show.
class Perforation extends StatelessWidget {
  const Perforation({super.key, this.cutColor, this.bleed = 0, this.height = 24});

  /// What shows through the notches; the page background by default.
  final Color? cutColor;

  /// How far the card's edges are beyond this widget's own, on each side.
  final double bleed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _PerforationPainter(cut: cutColor ?? c.bg, edge: c.line, dash: c.ink.withValues(alpha: 0.14), bleed: bleed),
        ),
      ),
    );
  }
}

class _PerforationPainter extends CustomPainter {
  _PerforationPainter({required this.cut, required this.edge, required this.dash, required this.bleed});

  final Color cut;
  final Color edge;
  final Color dash;
  final double bleed;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.height / 2;
    final y = size.height / 2;
    final left = Offset(-bleed - 1, y);
    final right = Offset(size.width + bleed + 1, y);

    // The dashes, between the notches, starting and ending on a whole dash.
    final from = left.dx + radius + 10;
    final to = right.dx - radius - 10;
    const dashLength = 5.0;
    const gap = 4.0;
    final count = ((to - from + gap) / (dashLength + gap)).floor();
    if (count > 0) {
      final spare = (to - from) - (count * dashLength + (count - 1) * gap);
      final paint = Paint()
        ..color = dash
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < count; i++) {
        final x = from + spare / 2 + i * (dashLength + gap);
        canvas.drawLine(Offset(x, y), Offset(x + dashLength, y), paint);
      }
    }

    final fill = Paint()..color = cut;
    final rim = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final centre in [left, right]) {
      canvas.drawCircle(centre, radius, fill);
      canvas.drawCircle(centre, radius - 0.5, rim);
    }
  }

  @override
  bool shouldRepaint(_PerforationPainter old) => old.cut != cut || old.edge != edge || old.dash != dash || old.bleed != bleed;
}
