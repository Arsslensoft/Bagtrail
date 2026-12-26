import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A rounded bar that fills to [value] (0 to 1) with an ease-out, and from
/// its old value to the new one when it changes, like the packing list's
/// progress or a bag's weight against its limit.
class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, this.color, this.trackColor, this.height = 6, this.semanticLabel, this.semanticValue});

  final double value;

  /// The fill; the accent by default.
  final Color? color;

  /// Behind the fill; `surface3` by default.
  final Color? trackColor;
  final double height;

  /// Names the bar, like "Items packed". Without one, screen readers skip it.
  final String? semanticLabel;

  /// Read out as its value; a percentage by default.
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fill = color ?? c.accent;
    final clamped = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      // The track takes the whole width it is given, not just the fill's.
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(color: trackColor ?? c.surface3),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: clamped),
            duration: Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 900),
            curve: Motion.out,
            builder: (context, shown, _) => TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: fill),
              duration: Motion.slow,
              builder: (context, ink, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: shown,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(height / 2),
                    gradient: LinearGradient(colors: [(ink ?? fill).withValues(alpha: 0.7), ink ?? fill]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: bar);
    return Semantics(
      container: true,
      label: semanticLabel,
      value: semanticValue ?? '${(clamped * 100).round()}%',
      excludeSemantics: true,
      child: bar,
    );
  }
}

/// A wizard's progress: one segment per step, filled up to the current one
/// as it advances, over "2/5 · Photos".
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.labels, required this.current});

  /// Each step's name.
  final List<String> labels;

  /// The step shown now, from 0.
  final int current;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final step = current.clamp(0, labels.length - 1);
    final duration = Motion.reduced(context) ? Duration.zero : Motion.slow;
    return Semantics(
      container: true,
      label: 'Progress',
      value: 'Step ${step + 1} of ${labels.length}: ${labels[step]}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: Container(
                      height: 4,
                      color: c.surface3,
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: duration,
                        curve: Motion.out,
                        widthFactor: i <= step ? 1 : 0,
                        child: AnimatedContainer(duration: duration, color: i < step ? c.accent : c.accentHover),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: Motion.medium,
            child: Text(
              '${step + 1}/${labels.length} · ${labels[step]}',
              key: ValueKey(step),
              style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
            ),
          ),
        ],
      ),
    );
  }
}
