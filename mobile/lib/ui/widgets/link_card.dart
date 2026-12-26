import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';

/// A card on the trip page that leads to one of the trip's tools: an icon
/// tile, a title, one line on where things stand, and an arrow. When the
/// status changes it slides in fresh.
///
/// Give it the same [heroTag] as the tool's [ToolHeader] and the icon tile
/// flies from the card to the tool's header as the page opens.
class LinkCard extends StatelessWidget {
  const LinkCard({
    super.key,
    required this.icon,
    required this.title,
    required this.status,
    required this.onTap,
    this.warn = false,
    this.heroTag,
    this.trailing,
  });

  final IconData icon;
  final String title;

  /// One line on where things stand, like "3 of 12 packed".
  final String status;

  /// Tints the status when it needs the traveller's attention.
  final bool warn;
  final VoidCallback onTap;

  /// Shared with the [ToolHeader] the card opens.
  final Object? heroTag;

  /// In place of the arrow, like a badge.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final tile = _LinkIcon(icon: icon);
    return Semantics(
      container: true,
      button: true,
      label: '$title, $status',
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.line),
          ),
          child: Row(
            children: [
              if (heroTag != null) Hero(tag: heroTag!, child: tile) else tile,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong),
                    AnimatedSwitcher(
                      duration: Motion.medium,
                      switchInCurve: Motion.out,
                      switchOutCurve: Motion.exit,
                      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Text(
                        status,
                        key: ValueKey(status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.small.copyWith(color: warn ? c.warn : c.text2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ?? Icon(Icons.arrow_forward_rounded, size: 19, color: c.text2),
            ],
          ),
        ),
      ),
    );
  }
}

class _LinkIcon extends StatelessWidget {
  const _LinkIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(13)),
      child: Icon(icon, size: 22, color: c.accent),
    );
  }
}
