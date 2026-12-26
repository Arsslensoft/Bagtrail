import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';

enum AppButtonKind {
  /// Filled with the accent, glowing a little: the one main action.
  primary,

  /// Outlined on the surface.
  secondary,

  /// Text only, in the accent.
  quiet,

  /// Filled red, for deleting.
  danger,
}

/// The app's buttons. [large] is the 56px size of docks and sheet actions.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.kind = AppButtonKind.primary,
    this.large = false,
    this.expand = false,
    this.busy = false,
  });

  const AppButton.secondary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.large = false,
    this.expand = false,
    this.busy = false,
  }) : kind = AppButtonKind.secondary;

  const AppButton.quiet({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.large = false,
    this.expand = false,
    this.busy = false,
  }) : kind = AppButtonKind.quiet;

  const AppButton.danger({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.large = false,
    this.expand = false,
    this.busy = false,
  }) : kind = AppButtonKind.danger;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonKind kind;
  final bool large;

  /// Fills the width it is given.
  final bool expand;

  /// Shows a spinner in place of the icon, and ignores taps.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onPressed != null && !busy;
    final (Color bg, Color fg, Color? border) = switch (kind) {
      AppButtonKind.primary => enabled ? (c.accent, c.onAccent, null) : (c.surface3, c.textMuted, null),
      AppButtonKind.secondary => (c.surface, enabled ? c.text : c.textMuted, enabled ? c.lineStrong : c.line),
      AppButtonKind.quiet => (Colors.transparent, enabled ? c.accent : c.textMuted, null),
      AppButtonKind.danger => enabled ? (c.dangerSolid, c.onDanger, null) : (c.surface3, c.textMuted, null),
    };
    final height = large ? 56.0 : 48.0;
    final radius = BorderRadius.circular(large ? 18 : 16);
    final glow = kind == AppButtonKind.primary && enabled
        ? [
            BoxShadow(
              color: c.accent.withValues(alpha: c.isDark ? 0.35 : 0.4),
              blurRadius: 34,
              spreadRadius: -14,
              offset: const Offset(0, 14),
            ),
          ]
        : null;

    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: fg))
        else if (icon != null)
          Icon(icon, size: 20, color: fg),
        if (busy || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: uiFont, fontSize: large ? 16 : 15, fontWeight: FontWeight.w600, color: fg),
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      // The node replaces the button's own, so it carries the tap that screen readers press.
      onTap: enabled ? onPressed : null,
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? onPressed : null,
        borderRadius: radius,
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          height: height,
          padding: EdgeInsets.symmetric(horizontal: large ? 22 : 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
            border: border == null ? null : Border.all(color: border),
            boxShadow: glow,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// The floating bar of main actions at the bottom of a page: pass it to
/// `AppPage.dock`. Usually one expanded [AppButton] and a [DockIconButton] or two.
class Dock extends StatelessWidget {
  const Dock({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(width: 10), child],
    ],
  );
}

/// The 56px frosted square beside the dock's main action.
class DockIconButton extends StatelessWidget {
  const DockIconButton({super.key, required this.icon, required this.label, this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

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
        semanticLabel: label,
        scale: 0.92,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: enabled ? c.glass : c.glassDisabled,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.ink.withValues(alpha: 0.1)),
            boxShadow: [BoxShadow(color: c.shadowSoft, blurRadius: 30, spreadRadius: -12, offset: const Offset(0, 12))],
          ),
          child: Icon(icon, color: enabled ? c.text : c.disabled),
        ),
      ),
    );
  }
}
