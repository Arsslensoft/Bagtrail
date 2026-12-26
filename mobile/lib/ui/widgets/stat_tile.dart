import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'time_widgets.dart';

/// A number over its label in a small card, counting up as it appears, like
/// a trip's "12 Bags". [danger] tints it red with a warning sign, for counts
/// that need attention, like items to declare.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.value, required this.label, this.danger = false, this.format});

  final num value;
  final String label;
  final bool danger;

  /// Formats the number; a whole number by default.
  final String Function(num value)? format;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final tone = danger ? c.danger : null;
    return Semantics(
      container: true,
      label: '${format?.call(value) ?? value} $label',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Motion.medium,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: danger ? Color.alphaBlend(c.dangerSolid.withValues(alpha: 0.08), c.surface) : c.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: danger ? c.dangerSolid.withValues(alpha: 0.22) : c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CountUp(
              value: value,
              format: format,
              style: t.mono(size: 26, color: tone ?? c.text).copyWith(letterSpacing: -0.52, height: 1.2),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                if (danger) ...[Icon(Icons.warning_amber_rounded, size: 14, color: tone), const SizedBox(width: 4)],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: tone ?? c.text2),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A count and what it counts, in a small outlined pill, like "4 items".
class StatPill extends StatelessWidget {
  const StatPill({super.key, required this.value, required this.label, this.danger = false});

  final num value;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = danger ? c.danger : c.text;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: danger ? Color.alphaBlend(c.dangerSolid.withValues(alpha: 0.1), c.surface) : c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: danger ? c.dangerSolid.withValues(alpha: 0.22) : c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$value $label',
            style: TextStyle(
              fontFamily: uiFont,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: ink,
              height: 1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
