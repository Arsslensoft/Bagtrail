import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';
import 'tints.dart';

/// How a [ToggleChip] looks when on.
enum ToggleChipStyle {
  /// Tinted with the accent: for options, like "Bought on the trip".
  accent,

  /// Filled with the text colour: for filters over a list, like "All 12".
  solid,
}

/// A chip that is on or off, announced as a toggle button. It springs a
/// little when pressed and eases between its looks.
class ToggleChip extends StatelessWidget {
  const ToggleChip({
    super.key,
    required this.selected,
    required this.onTap,
    required this.label,
    this.icon,
    this.count,
    this.semanticLabel,
    this.style = ToggleChipStyle.accent,
  });

  final bool selected;
  final VoidCallback onTap;
  final String label;
  final IconData? icon;

  /// A number after the label, in mono, like how many items a filter shows.
  final int? count;

  /// Read out in place of [label] and [count].
  final String? semanticLabel;
  final ToggleChipStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final solid = style == ToggleChipStyle.solid;
    final (Color bg, Color fg, Color border) = switch ((selected, solid)) {
      (true, false) => (c.tintOver(c.accent, 0.14), c.accentText, c.accent.withValues(alpha: 0.4)),
      (true, true) => (c.text, c.onText, c.text),
      (false, false) => (c.surface2, c.text2, c.line),
      (false, true) => (c.surface, c.textBody, c.line),
    };
    void tap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      container: true,
      toggled: selected,
      button: true,
      label: semanticLabel ?? (count == null ? label : '$label, $count'),
      onTap: tap,
      excludeSemantics: true,
      child: Pressable(
        onTap: tap,
        haptic: false,
        scale: 0.94,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          height: solid ? 36 : 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: fg),
                  duration: Motion.medium,
                  builder: (context, color, _) => Icon(icon, size: 16, color: color),
                ),
                const SizedBox(width: 6),
              ],
              AnimatedDefaultTextStyle(
                duration: Motion.medium,
                style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: fg, height: 1.2),
                child: Text(label, maxLines: 1),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                AnimatedDefaultTextStyle(
                  duration: Motion.medium,
                  style: TextStyle(
                    fontFamily: monoFont,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.72),
                    fontFeatures: const [FontFeature.tabularFigures()],
                    height: 1.2,
                  ),
                  child: Text('$count'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
