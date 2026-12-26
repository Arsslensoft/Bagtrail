import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';

/// The 44px round icon button of the top bars.
class CircleButton extends StatelessWidget {
  const CircleButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
    this.size = 44,
    this.glass = false,
    this.color,
    this.badge = false,
    this.flat = false,
  });

  final IconData icon;

  /// Read out by screen readers and shown on long press.
  final String label;
  final VoidCallback? onPressed;
  final double size;

  /// Frosted, for buttons over a photo or the camera.
  final bool glass;

  /// The icon's colour; the text colour by default.
  final Color? color;

  /// A small accent dot in the corner.
  final bool badge;

  /// Just the icon, without the round fill and rim, as beside a section title.
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onPressed != null;
    return Tooltip(
      message: label,
      // The button already says its label; iOS would read the tooltip after it again.
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onPressed,
        scale: 0.92,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(size / 2),
        child: AnimatedContainer(
          duration: Motion.medium,
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: flat ? c.surface.withValues(alpha: 0) : (glass ? c.glass : c.surface),
            border: Border.all(color: flat ? c.line.withValues(alpha: 0) : (glass ? c.ink.withValues(alpha: 0.1) : c.line)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: size * 0.5, color: enabled ? (color ?? c.text) : c.disabled),
              if (badge)
                Positioned(
                  top: size * 0.2,
                  right: size * 0.2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: c.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.surface, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
