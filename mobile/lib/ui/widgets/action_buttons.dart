import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'actions.dart';
import 'pressable.dart';

/// The actions as 44px icon buttons, the destructive ones last and tinted
/// red, so that one to three of them are a tap away. More than that go in
/// a menu behind one "more" button named [semanticLabel].
///
/// ```dart
/// ActionButtons(
///   framed: true,
///   semanticLabel: 'Trip options',
///   actions: [
///     AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: edit),
///     AppAction(
///       label: 'Delete',
///       icon: Icons.delete_outline_rounded,
///       onSelect: delete,
///       confirm: ActionConfirm(title: 'Delete trip?', message: 'Gone for good.', confirmLabel: 'Delete'),
///     ),
///   ],
/// )
/// ```
class ActionButtons extends StatelessWidget {
  const ActionButtons({super.key, required this.actions, required this.semanticLabel, this.framed = false});

  final List<AppAction> actions;

  /// Names the group of buttons, and the "more" button when they don't fit.
  final String semanticLabel;

  /// Draws the buttons in one outlined pill, as in top bars.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ordered = destructiveLast(actions);
    final children = ordered.length <= maxShownActions
        ? [for (final action in ordered) _IconAction(action: action, framed: framed)]
        : [_MoreButton(label: semanticLabel, actions: ordered, framed: framed)];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: AnimatedContainer(
        duration: Motion.medium,
        decoration: framed
            ? BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: c.line),
              )
            : const BoxDecoration(),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.action, required this.framed});

  final AppAction action;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Red in a top bar; beside a section title it stays quiet.
    final color = action.isDestructive && framed ? c.danger : (framed ? c.text : c.text2);
    return _RoundIcon(icon: action.icon, label: action.label, color: color, onTap: () => runAction(context, action));
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.label, required this.actions, required this.framed});

  final String label;
  final List<AppAction> actions;
  final bool framed;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (anchor) => _RoundIcon(
      icon: Icons.more_horiz_rounded,
      label: label,
      color: framed ? context.c.text : context.c.text2,
      opensMenu: true,
      onTap: () => showActionMenu(context, anchor: anchor, actions: actions),
    ),
  );
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.label, required this.color, required this.onTap, this.opensMenu = false});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool opensMenu;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      onTapHint: opensMenu ? 'Show options' : null,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 22, color: color)),
      ),
    ),
  );
}
