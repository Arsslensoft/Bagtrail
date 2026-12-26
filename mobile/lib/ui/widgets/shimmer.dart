import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A sheen that sweeps over [child] again and again, for placeholders while
/// something loads. Build the shapes with [SkeletonBox] and [SkeletonLines].
/// Still when the phone asks for less motion.
///
/// It never settles: in widget tests, pump a duration rather than
/// `pumpAndSettle`, or turn animations off.
///
/// ```dart
/// Shimmer(
///   child: Column(children: [SkeletonBox(height: 120), SizedBox(height: 12), SkeletonLines(lines: 2)]),
/// )
/// ```
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.period = const Duration(milliseconds: 1500), this.semanticLabel = 'Loading'});

  final Widget child;
  final Duration period;

  /// Read out in place of the shapes.
  final String semanticLabel;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shine = c.isDark ? Colors.white.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.75);
    return Semantics(
      label: widget.semanticLabel,
      liveRegion: true,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          if (Motion.reduced(context)) return child!;
          final x = -2.0 + 4.0 * Curves.easeInOutSine.transform(_controller.value);
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(x - 1, -0.3),
              end: Alignment(x + 1, 0.3),
              colors: [shine.withValues(alpha: 0), shine, shine.withValues(alpha: 0)],
              stops: const [0.25, 0.5, 0.75],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

/// A rounded placeholder block, for a card, a photo or a tile.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 16, this.radius = 12, this.circle = false});

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: circle ? height : width,
      height: height,
      decoration: BoxDecoration(
        color: c.isDark ? c.surface3 : c.surface3.withValues(alpha: 0.8),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// A few lines of placeholder text, the last one shorter.
class SkeletonLines extends StatelessWidget {
  const SkeletonLines({super.key, this.lines = 3, this.height = 12, this.gap = 10, this.lastWidth = 0.6});

  final int lines;
  final double height;
  final double gap;

  /// The last line's width, as a fraction of the others'.
  final double lastWidth;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < lines; i++) ...[
        if (i > 0) SizedBox(height: gap),
        FractionallySizedBox(
          widthFactor: i == lines - 1 && lines > 1 ? lastWidth : 1,
          child: SkeletonBox(height: height, radius: height / 2),
        ),
      ],
    ],
  );
}

/// A card-shaped placeholder: a tile and two lines, as a list row looks
/// before it loads.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key, this.tile = 44});

  final double tile;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.c.surface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: context.c.line),
    ),
    child: Row(
      children: [
        SkeletonBox(width: tile, height: tile, radius: 14),
        const SizedBox(width: 14),
        const Expanded(child: SkeletonLines(lines: 2, lastWidth: 0.45)),
      ],
    ),
  );
}
