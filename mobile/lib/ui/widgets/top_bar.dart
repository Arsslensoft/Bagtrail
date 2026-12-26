import 'package:flutter/material.dart';

import 'circle_button.dart';

/// The row at the top of a page: a back button or something of the
/// page's own on the left, an optional centre, and actions on the right.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.onBack, this.backLabel = 'Go back', this.start, this.center, this.actions = const []});

  /// Shows a back button that calls this.
  final VoidCallback? onBack;
  final String backLabel;

  /// Shown on the left when there is no back button.
  final Widget? start;
  final Widget? center;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44),
          child: onBack != null
              ? CircleButton(icon: Icons.chevron_left_rounded, label: backLabel, onPressed: onBack)
              : start ?? const SizedBox(),
        ),
        const SizedBox(width: 8),
        Expanded(child: Center(child: center ?? const SizedBox())),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final (i, action) in actions.indexed) ...[if (i > 0) const SizedBox(width: 8), action],
            ],
          ),
        ),
      ],
    ),
  );
}
