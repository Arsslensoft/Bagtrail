import 'package:flutter/widgets.dart';

import '../../ui/ui.dart';

/// Grows and shrinks smoothly as [child] changes size, like a note that
/// appears under a field or a search box that opens. When the phone asks
/// for less motion it just changes size: an [AnimatedSize] can't run with
/// no duration, as it would relayout itself mid-layout.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.alignment = Alignment.topCenter});

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return AnimatedSize(duration: Motion.medium, curve: Motion.out, alignment: alignment, child: child);
  }
}
