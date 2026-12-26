import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Bags' colours as small overlapping squares, like a hand of cards: the
/// bags on a trip at a glance. They pop in one after another. Decorative.
class HueStack extends StatelessWidget {
  const HueStack({super.key, required this.colors, this.max = 4, this.size = 26, this.borderColor});

  final List<Color> colors;

  /// Shows at most this many.
  final int max;
  final double size;

  /// The rim that sets each square off from the next: the card's colour,
  /// the surface by default.
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shown = colors.take(max).toList();
    final overlap = size * 0.3;
    final reduced = Motion.reduced(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: size,
        width: shown.isEmpty ? 0 : size + (shown.length - 1) * (size - overlap),
        child: Stack(
          children: [
            for (final (i, hue) in shown.indexed)
              Positioned(
                left: i * (size - overlap),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: reduced ? Duration.zero : Duration(milliseconds: 420 + i * 70),
                  curve: Interval(i * 70 / (420 + i * 70), 1, curve: Motion.pop),
                  builder: (context, t, child) => Transform.scale(scale: t, child: child),
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: hue,
                      borderRadius: BorderRadius.circular(size * 0.35),
                      border: Border.all(color: borderColor ?? c.surface, width: 2),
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
