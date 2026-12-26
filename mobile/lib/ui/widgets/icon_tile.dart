import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// An icon on a tinted rounded square, beside titles and in rows.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.size = 44, this.color});

  final IconData icon;
  final double size;

  /// The tint; the accent by default.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.c.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size > 48 ? 18 : 14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withValues(alpha: 0.2), tint.withValues(alpha: 0.1)],
        ),
        border: Border.all(color: tint.withValues(alpha: 0.12)),
      ),
      child: Icon(icon, size: size > 48 ? 28 : 22, color: tint),
    );
  }
}
