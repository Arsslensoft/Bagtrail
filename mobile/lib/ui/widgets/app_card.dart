import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';
import 'tints.dart';

/// The app's card: a surface with a hairline border and generous corners.
/// With [onTap] it presses in like a button.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(18),
    this.radius = 22,
    this.color,
    this.borderColor,
    this.gradient,
    this.semanticLabel,
    this.elevated = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// The fill; the surface by default.
  final Color? color;
  final Color? borderColor;

  /// Painted over the fill, for hero cards.
  final Gradient? gradient;
  final String? semanticLabel;

  /// Adds a soft drop shadow, for the card that leads a page.
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shape = BorderRadius.circular(radius);
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? c.surface,
        gradient: gradient,
        borderRadius: shape,
        border: Border.all(color: borderColor ?? c.line),
        boxShadow: elevated ? [BoxShadow(color: c.shadowSoft, blurRadius: 40, spreadRadius: -18, offset: const Offset(0, 22))] : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
    if (onTap == null && onLongPress == null) return Semantics(container: true, label: semanticLabel, child: card);
    return Pressable(onTap: onTap, onLongPress: onLongPress, scale: 0.985, borderRadius: shape, semanticLabel: semanticLabel, child: card);
  }
}

/// A heading over a group of cards, with an optional note or button on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing, this.padding = const EdgeInsets.fromLTRB(2, 28, 2, 12)});

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: context.t.section)),
        ),
        if (trailing != null)
          DefaultTextStyle.merge(
            style: context.t.small.copyWith(color: context.c.text3),
            child: trailing!,
          ),
      ],
    ),
  );
}

/// A small rounded label, like "Outgoing" or "Cabin".
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, this.icon, this.color, this.filled = false});

  final String label;
  final IconData? icon;

  /// The tint; the accent by default.
  final Color? color;

  /// Solid fill with contrasting ink, in place of the soft tint.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = color ?? c.accent;
    final ink = filled
        ? (ThemeData.estimateBrightnessForColor(tint) == Brightness.dark ? Colors.white : const Color(0xFF0B0D10))
        : (color == null ? c.accentText : tint);
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(color: filled ? tint : tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: ink), const SizedBox(width: 4)],
          Text(
            label,
            style: TextStyle(fontFamily: uiFont, fontSize: 12, fontWeight: FontWeight.w600, color: ink, height: 1),
          ),
        ],
      ),
    );
  }
}
