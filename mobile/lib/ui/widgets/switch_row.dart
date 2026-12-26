import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'icon_tile.dart';

/// A setting that is on or off: a title, a line under it, and a switch.
/// The whole row takes the tap, and screen readers hear one toggle.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, required this.value, required this.onChanged, this.subtitle, this.icon});

  final String title;
  final String? subtitle;
  final bool value;

  /// Null to show it switched as it is, without taking taps.
  final ValueChanged<bool>? onChanged;

  /// Shown in a small tinted tile on the left.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final enabled = onChanged != null;
    void toggle() {
      HapticFeedback.selectionClick();
      onChanged!(!value);
    }

    return Semantics(
      container: true,
      toggled: value,
      enabled: enabled,
      label: subtitle == null ? title : '$title, $subtitle',
      onTap: enabled ? toggle : null,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: enabled ? toggle : null,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  if (icon != null) ...[IconTile(icon: icon!, size: 40), const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: t.bodyStrong.copyWith(color: enabled ? null : context.c.textMuted)),
                        if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: t.caption)],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(value: value, onChanged: enabled ? (_) => toggle() : null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
