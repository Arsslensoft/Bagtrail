import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A field of faint dots, like graph paper, fading out towards the bottom:
/// the backdrop behind a trip's header. It fills the space it is given, so
/// put it in a [Positioned.fill] behind the content. Decorative.
class DotGrid extends StatelessWidget {
  const DotGrid({super.key, this.spacing = 16, this.dot = 1.1, this.color, this.fade = true});

  final double spacing;

  /// Each dot's radius.
  final double dot;

  /// The dots; faint ink by default.
  final Color? color;

  /// Fades the grid out from 10% down to nothing at 92%.
  final bool fade;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final grid = CustomPaint(
      size: Size.infinite,
      painter: _DotPainter(
        color: color ?? c.ink.withValues(alpha: c.isDark ? 0.08 : 0.11),
        spacing: spacing,
        dot: dot,
      ),
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: fade
            ? ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black, Colors.transparent],
                  stops: [0.1, 0.92],
                ).createShader(bounds),
                child: grid,
              )
            : grid,
      ),
    );
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter({required this.color, required this.spacing, required this.dot});

  final Color color;
  final double spacing;
  final double dot;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = spacing / 2; y < size.height; y += spacing) {
      for (var x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), dot, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.color != color || old.spacing != spacing || old.dot != dot;
}
