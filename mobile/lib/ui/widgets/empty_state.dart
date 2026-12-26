import 'package:flutter/material.dart';

import '../illustrations/illustration.dart';
import '../theme/app_theme.dart';
import 'rise.dart';

/// What a page shows while it has nothing: a scene, a title, a line on what
/// to do, and the buttons that do it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.scene,
    this.icon,
    this.actions = const [],
    this.compact = false,
  });

  final String title;
  final String body;

  /// The illustration over the title.
  final Ill? scene;

  /// A tinted icon in place of a scene, for small empty states.
  final IconData? icon;
  final List<Widget> actions;

  /// Less space around it, for an empty section inside a page.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 20 : 36, horizontal: 8),
      child: Column(
        children: [
          if (scene != null)
            Rise(index: 1, child: Illustration(scene!, height: compact ? 140 : 210))
          else if (icon != null)
            Rise(
              index: 1,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(22)),
                child: Icon(icon, size: 34, color: c.accent),
              ),
            ),
          SizedBox(height: scene != null ? 18 : 20),
          Rise(
            index: 2,
            child: Text(title, textAlign: TextAlign.center, style: t.headline),
          ),
          const SizedBox(height: 6),
          Rise(
            index: 3,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(body, textAlign: TextAlign.center, style: t.small),
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 24),
            Rise(
              index: 4,
              child: Column(
                children: [
                  for (final (i, action) in actions.indexed) ...[if (i > 0) const SizedBox(height: 8), action],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
