import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The background and text colour of a customs tag of severity [color]:
/// `error`, `warning`, `info` or anything else for a neutral tag (the
/// `color` of a `ProductCustomsTag`; pass an enum's `name`).
///
/// The fill is already blended over [on] (the card behind it, the surface
/// by default), so the pair can be checked for contrast.
({Color bg, Color fg}) customsTone(AppColors c, String color, {Color? on}) {
  final under = on ?? c.surface;
  Color fill(Color tint, double amount) => Color.alphaBlend(tint.withValues(alpha: amount), under);
  return switch (color) {
    'error' => (bg: fill(c.dangerSolid, 0.14), fg: c.danger),
    'warning' => (bg: fill(c.warnSolid, 0.13), fg: c.warn),
    'info' => (bg: fill(c.infoSolid, 0.13), fg: c.info),
    _ => (bg: fill(c.ink, 0.07), fg: c.textBody),
  };
}

/// A customs tag on an item, like "Declare" or "Medication Check", tinted
/// by its severity.
///
/// ```dart
/// CustomsChip(label: tag.label, color: tag.color)
/// ```
class CustomsChip extends StatelessWidget {
  const CustomsChip({super.key, required this.label, required this.color, this.count});

  final String label;

  /// The tag's severity: `error`, `warning`, `info` or `default`.
  final String color;

  /// Shown before the label, as in a trip's summary: "3 · Declare".
  final int? count;

  @override
  Widget build(BuildContext context) {
    final tone = customsTone(context.c, color);
    final large = count != null;
    return Container(
      height: large ? 26 : 22,
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(large ? 8 : 7)),
      child: Center(
        widthFactor: 1,
        child: Text(
          large ? '$count · $label' : label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontFamily: uiFont,
            fontSize: large ? 12 : 11,
            fontWeight: large ? FontWeight.w600 : FontWeight.w700,
            color: tone.fg,
            height: 1,
          ),
        ),
      ),
    );
  }
}
