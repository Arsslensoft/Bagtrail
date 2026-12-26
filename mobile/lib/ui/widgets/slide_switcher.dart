import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Slides its [child] in from the side it is coming from, fading, each
/// time the child's key changes: from the right going forward ([direction]
/// 1), from the left going back (-1). For wizard steps and tabs. Give each
/// view its own key, like `KeyedSubtree(key: ValueKey(step), child: ...)`.
class SlideSwitcher extends StatelessWidget {
  const SlideSwitcher({super.key, required this.child, this.direction = 1, this.distance = 36});

  final Widget child;

  /// 1 when moving forward, -1 when going back.
  final int direction;

  /// How far the views travel, in logical pixels.
  final double distance;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return AnimatedSwitcher(
      duration: reduced ? Duration.zero : Motion.slow,
      reverseDuration: reduced ? Duration.zero : Motion.fast,
      switchInCurve: Motion.out,
      switchOutCurve: Motion.exit,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
      transitionBuilder: (view, animation) {
        final incoming = view.key == child.key;
        // The new view comes in from the side ahead; the old one leaves towards the side behind.
        final from = incoming ? direction * distance : -direction * distance;
        return AnimatedBuilder(
          animation: animation,
          child: view,
          builder: (context, view) => Opacity(
            opacity: animation.value.clamp(0, 1),
            child: Transform.translate(offset: Offset(from * (1 - animation.value), 0), child: view),
          ),
        );
      },
      child: child,
    );
  }
}
