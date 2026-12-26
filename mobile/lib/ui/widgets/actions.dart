import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'app_sheet.dart';

/// What a destructive [AppAction] asks before it runs.
@immutable
class ActionConfirm {
  const ActionConfirm({required this.title, required this.message, required this.confirmLabel});

  final String title;
  final String message;

  /// The red button's label, like "Delete".
  final String confirmLabel;
}

/// Something to do with a trip, bag or item: a button, a swipe action or a
/// menu entry. The Capacitor app's `Action`; renamed, since Flutter has an
/// `Action` class of its own.
@immutable
class AppAction {
  const AppAction({required this.label, required this.icon, required this.onSelect, this.confirm, this.danger = false});

  /// Shown under the icon, in menus, and read out by screen readers.
  final String label;
  final IconData icon;
  final VoidCallback onSelect;

  /// Destructive actions are set apart, tinted red, and confirmed first.
  final ActionConfirm? confirm;

  /// Set apart and tinted red like a destructive action, but runs at once:
  /// for actions the page can undo.
  final bool danger;

  /// Confirmed or [danger]: drawn red and kept last.
  bool get isDestructive => confirm != null || danger;
}

/// Whether [action] is set apart and drawn red.
bool isDestructive(AppAction action) => action.isDestructive;

/// Up to this many actions show as buttons; past it, the rest go in a menu.
const maxShownActions = 3;

/// [actions] with the destructive ones moved to the end, each group in its own order.
List<AppAction> destructiveLast(Iterable<AppAction> actions) => [
  ...actions.where((a) => !a.isDestructive),
  ...actions.where((a) => a.isDestructive),
];

/// Runs [action], first asking with [showConfirmSheet] when it needs
/// confirming. Resolves to whether it ran.
Future<bool> runAction(BuildContext context, AppAction action) async {
  final confirm = action.confirm;
  if (confirm == null) {
    action.onSelect();
    return true;
  }
  final confirmed = await showConfirmSheet(
    context,
    title: confirm.title,
    message: confirm.message,
    confirmLabel: confirm.confirmLabel,
    icon: action.icon,
  );
  if (!confirmed) return false;
  unawaited(HapticFeedback.mediumImpact());
  action.onSelect();
  return true;
}

/// Opens [ActionMenu] under [anchor] (the button that opens it), aligned to
/// its right edge, and runs the action picked with [runAction] unless [run]
/// is false. Resolves once the menu has closed (and the action has run), to
/// the action picked or null.
Future<AppAction?> showActionMenu(
  BuildContext context, {
  required BuildContext anchor,
  required List<AppAction> actions,
  bool run = true,
}) async {
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  final rect = box == null || overlay == null
      ? Rect.zero
      : Rect.fromPoints(
          box.localToGlobal(Offset.zero, ancestor: overlay),
          box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
        );
  unawaited(HapticFeedback.selectionClick());
  final picked = await Navigator.of(context).push<AppAction>(_ActionMenuRoute(anchor: rect, actions: actions));
  if (run && picked != null && context.mounted) await runAction(context, picked);
  return picked;
}

/// The actions that don't fit as buttons, in a frosted card, with the
/// destructive ones set apart at the end. Opened by [showActionMenu].
class ActionMenu extends StatelessWidget {
  const ActionMenu({super.key, required this.actions, required this.onSelect});

  final List<AppAction> actions;
  final ValueChanged<AppAction> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final safe = actions.where((a) => !a.isDestructive).toList();
    final destructive = actions.where((a) => a.isDestructive).toList();
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Menu',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: c.shadow, blurRadius: 60, spreadRadius: -12, offset: const Offset(0, 24))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              constraints: const BoxConstraints(minWidth: 210, maxWidth: 300),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: c.menu,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.ink.withValues(alpha: 0.1)),
              ),
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final action in safe) _MenuItem(action: action, onTap: () => onSelect(action)),
                    if (safe.isNotEmpty && destructive.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Divider(height: 1, color: c.line),
                      ),
                    for (final action in destructive) _MenuItem(action: action, onTap: () => onSelect(action)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.action, required this.onTap});

  final AppAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = action.isDestructive ? c.danger : c.text;
    return Semantics(
      container: true,
      button: true,
      label: action.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(action.icon, size: 20, color: color),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      action.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: uiFont, fontSize: 15, fontWeight: FontWeight.w500, color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pops the menu in from the corner of its button: it scales up with a
/// little spring and fades in, and the page behind stays as it is.
class _ActionMenuRoute extends PopupRoute<AppAction> {
  _ActionMenuRoute({required this.anchor, required this.actions});

  final Rect anchor;
  final List<AppAction> actions;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Close menu';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => Motion.fast;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // Opens downwards unless the button is in the lower part of the screen.
    final below = anchor.center.dy < size.height * 0.6;
    final right = (size.width - anchor.right).clamp(12.0, size.width);
    return Stack(
      children: [
        Positioned(
          right: right,
          top: below ? anchor.bottom + 6 : null,
          bottom: below ? null : size.height - anchor.top + 6,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height - padding.vertical - 24, maxWidth: size.width - 24),
            child: SingleChildScrollView(
              clipBehavior: Clip.none,
              child: ActionMenu(actions: actions, onSelect: (action) => Navigator.of(context).pop(action)),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (Motion.reduced(context)) return FadeTransition(opacity: animation, child: child);
    final below = anchor.center.dy < MediaQuery.sizeOf(context).height * 0.6;
    final scale = CurvedAnimation(parent: animation, curve: Motion.spring, reverseCurve: Motion.exit);
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.5), reverseCurve: Curves.easeIn),
      child: ScaleTransition(
        scale: Tween(begin: 0.86, end: 1.0).animate(scale),
        alignment: below ? Alignment.topRight : Alignment.bottomRight,
        child: child,
      ),
    );
  }
}
