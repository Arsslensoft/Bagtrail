import 'package:flutter/widgets.dart';

import '../theme/motion.dart';

/// A staggered entrance: the child fades in and rises 16px, after a delay
/// set by its [index] in its group. The `lo-rise` animation of the
/// Capacitor app.
class Rise extends StatefulWidget {
  const Rise({super.key, required this.child, this.index = 0, this.delay = Duration.zero, this.offset = 16});

  final Widget child;

  /// The child's position in its group; each step waits [Motion.stagger] longer.
  final int index;

  /// Waited before the first step.
  final Duration delay;

  /// How far below its place the child starts, in logical pixels.
  final double offset;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final Duration _wait = widget.delay + Motion.stagger * widget.index;

  // The wait is part of the animation, not a timer, so tests can settle it.
  late final AnimationController _controller = AnimationController(vsync: this, duration: _wait + Motion.rise);
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Interval(_wait.inMicroseconds / (_wait + Motion.rise).inMicroseconds, 1, curve: Motion.out),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _curve.value.clamp(0, 1),
      child: Transform.translate(offset: Offset(0, widget.offset * (1 - _curve.value)), child: child),
    ),
  );
}
