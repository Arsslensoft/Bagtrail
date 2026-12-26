import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'rise.dart';

/// The icon tile and title at the top of a trip tool's page, like the
/// packing list's, rising in after the top bar. Pass the [heroTag] of the
/// [LinkCard] that opened the page and the tile flies over from it.
class ToolHeader extends StatelessWidget {
  const ToolHeader({super.key, required this.icon, required this.title, this.subtitle, this.heroTag});

  final IconData icon;
  final String title;

  /// Shown under the title, like the trip's name.
  final String? subtitle;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final tile = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.accent.withValues(alpha: 0.2), c.accent.withValues(alpha: 0.1)],
        ),
        border: Border.all(color: c.accent.withValues(alpha: 0.14)),
      ),
      child: Icon(icon, size: 30, color: c.accent),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Rise(
        index: 1,
        child: Row(
          children: [
            if (heroTag != null) Hero(tag: heroTag!, child: tile) else tile,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(header: true, child: Text(title, style: t.title)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.small),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
