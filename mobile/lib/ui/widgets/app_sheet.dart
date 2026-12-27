import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'app_page.dart';
import 'buttons.dart';
import 'icon_tile.dart';
import 'rise.dart';
import 'top_bar.dart';

/// Opens [builder]'s sheet as a screen of its own, pushed over the page
/// with the platform's transition (and iOS's swipe back). Resolves to what
/// the sheet pops with.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  _dropFocus();
  return Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: builder));
}

/// Takes the focus from the field being typed in, before a sheet covers it. The page would otherwise give it
/// back as the sheet closes: the keyboard comes up again, and the page scrolls to a field the traveller had left.
void _dropFocus() => FocusManager.instance.primaryFocus?.unfocus();

/// A form or detail opened over a page: a back button, an icon tile with
/// the title, scrolling content, and actions pinned at the bottom. The
/// Capacitor app's `Sheet`.
class AppSheet extends StatelessWidget {
  const AppSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.children = const [],
    this.actions = const [],
    this.onClose,
    this.topActions = const [],
    this.closeLabel = 'Go back',
  });

  final String title;
  final String? subtitle;

  /// Shown in a tinted tile beside the title.
  final IconData? icon;
  final List<Widget> children;

  /// Pinned at the bottom, side by side; usually [AppButton]s with `large`.
  final List<Widget> actions;

  /// Called by the back button; pops the sheet by default.
  final VoidCallback? onClose;

  /// Buttons on the right of the top bar.
  final List<Widget> topActions;
  final String closeLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: c.bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final gutter = columnGutter(constraints.maxWidth);
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, padding.top + 16, gutter, 8),
                child: TopBar(onBack: onClose ?? () => Navigator.of(context).maybePop(), backLabel: closeLabel, actions: topActions),
              ),
              Expanded(
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 28 + (actions.isEmpty ? padding.bottom : 0)),
                  children: [
                    Rise(
                      child: Row(
                        children: [
                          if (icon != null) ...[IconTile(icon: icon!, size: 56), const SizedBox(width: 14)],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(header: true, namesRoute: true, container: true, child: Text(title, style: t.title)),
                                if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle!, style: t.small)],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (final (i, child) in children.indexed) Rise(index: i + 1, child: child),
                  ],
                ),
              ),
              if (actions.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 12, gutter, padding.bottom + 16),
                    child: Row(
                      children: [
                        for (final (i, action) in actions.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: action)],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Asks before something that can't be undone. Resolves to true when the
/// traveller confirms. [icon], when given, sits over the title in a tile,
/// red when [destructive].
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = true,
  IconData? icon,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    // As tall as its text needs: a long message scrolls, with the buttons still in view.
    isScrollControlled: true,
    builder: (context) {
      final t = context.t;
      return Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (icon != null) ...[
                      IconTile(icon: icon, size: 52, color: destructive ? context.c.danger : null),
                      const SizedBox(height: 16),
                    ],
                    Text(title, style: t.headline),
                    const SizedBox(height: 8),
                    Text(message, style: t.body.copyWith(color: context.c.textBody)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: AppButton.secondary(label: cancelLabel, large: true, expand: true, onPressed: () => Navigator.pop(context, false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: destructive
                      ? AppButton.danger(label: confirmLabel, large: true, expand: true, onPressed: () => Navigator.pop(context, true))
                      : AppButton(label: confirmLabel, large: true, expand: true, onPressed: () => Navigator.pop(context, true)),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return confirmed ?? false;
}

/// One choice in [showChoiceSheet].
class SheetChoice<T> {
  const SheetChoice(this.value, this.label, {this.icon, this.subtitle, this.destructive = false});

  final T value;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final bool destructive;
}

/// A short list of choices sliding up from the bottom, like "Take a photo"
/// or "Pick from files". Resolves to the one picked, or null.
Future<T?> showChoiceSheet<T>(BuildContext context, {String? title, required List<SheetChoice<T>> choices}) {
  _dropFocus();
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final c = context.c;
      final t = context.t;
      return Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Text(title, style: t.section),
              ),
            for (final choice in choices)
              ListTile(
                leading: choice.icon == null ? null : Icon(choice.icon, color: choice.destructive ? c.danger : c.text2),
                title: Text(choice.label, style: t.bodyStrong.copyWith(color: choice.destructive ? c.danger : c.text)),
                subtitle: choice.subtitle == null ? null : Text(choice.subtitle!, style: t.caption),
                minTileHeight: 56,
                onTap: () => Navigator.pop(context, choice.value),
              ),
          ],
        ),
      );
    },
  );
}
