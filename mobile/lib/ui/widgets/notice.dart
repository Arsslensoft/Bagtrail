import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'circle_button.dart';
import 'pressable.dart';

/// What a [Notice] is about, which sets its colour and icon.
enum NoticeTone { info, success, warning, error }

/// A tinted note inside a page, like "No trips match your search" or a
/// failed export: an icon, an optional title, the message, and optionally
/// a link-like action and a way to dismiss it. The Capacitor app's MUI
/// `Alert`. Errors and warnings are announced as they appear.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.message,
    this.tone = NoticeTone.info,
    this.title,
    this.actionLabel,
    this.onAction,
    this.onClose,
    this.icon,
  });

  final String message;
  final NoticeTone tone;
  final String? title;

  /// A short action under the message, like "Go back", in the tone's colour.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Shows a close button that calls this.
  final VoidCallback? onClose;

  /// In place of the tone's icon.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final (Color solid, Color ink, IconData glyph) = switch (tone) {
      NoticeTone.info => (c.infoSolid, c.info, Icons.info_outline_rounded),
      NoticeTone.success => (c.success, c.success, Icons.check_circle_outline_rounded),
      NoticeTone.warning => (c.warnSolid, c.warn, Icons.warning_amber_rounded),
      NoticeTone.error => (c.dangerSolid, c.danger, Icons.error_outline_rounded),
    };
    final body = Container(
      padding: EdgeInsets.fromLTRB(14, 12, onClose == null ? 14 : 44, 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(solid.withValues(alpha: c.isDark ? 0.1 : 0.09), c.surface),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: solid.withValues(alpha: 0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon ?? glyph, size: 20, color: ink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[Text(title!, style: t.smallStrong.copyWith(color: c.text)), const SizedBox(height: 2)],
                  Text(message, style: t.small.copyWith(color: c.textBody, height: 1.45)),
                  if (actionLabel != null && onAction != null) _Action(label: actionLabel!, color: ink, onTap: onAction!),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      liveRegion: tone == NoticeTone.error || tone == NoticeTone.warning,
      child: onClose == null
          ? body
          : Stack(
              children: [
                body,
                Positioned(
                  top: 0,
                  right: 0,
                  child: CircleButton(icon: Icons.close_rounded, label: 'Dismiss', onPressed: onClose, color: c.text2, flat: true),
                ),
              ],
            ),
    );
  }
}

/// The notice's action: bold text in its tone with an arrow, a 44px target.
class _Action extends StatelessWidget {
  const _Action({required this.label, required this.color, required this.onTap});

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      scale: 0.96,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w600, color: color),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_forward_rounded, size: 16, color: color),
          ],
        ),
      ),
    ),
  );
}
