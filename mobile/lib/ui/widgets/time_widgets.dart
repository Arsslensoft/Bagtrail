import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../theme/motion.dart';

/// Rebuilds with the time now every [interval], for countdowns and
/// "2m ago" labels. The clock comes from [clockProvider], so tests can fix it.
class NowBuilder extends ConsumerStatefulWidget {
  const NowBuilder({super.key, required this.builder, this.interval = const Duration(seconds: 1)});

  final Widget Function(BuildContext context, DateTime now) builder;
  final Duration interval;

  @override
  ConsumerState<NowBuilder> createState() => _NowBuilderState();
}

class _NowBuilderState extends ConsumerState<NowBuilder> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, ref.watch(clockProvider)());
}

/// A number that counts up to [value] with an ease-out, and from its old
/// value to the new one when it changes.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, this.style, this.duration = const Duration(milliseconds: 900), this.format});

  final num value;
  final TextStyle? style;
  final Duration duration;

  /// Formats the number shown; rounds to a whole number by default.
  final String Function(num value)? format;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: Motion.reduced(context) ? Duration.zero : duration,
    curve: Curves.easeOutCubic,
    builder: (context, shown, _) => Text(format?.call(shown) ?? shown.round().toString(), style: style),
  );
}

/// Splits a duration into the parts a countdown shows.
({int days, String hours, String minutes, String seconds}) countdownParts(Duration left) {
  final clamped = left.isNegative ? Duration.zero : left;
  String pad(int n) => n.toString().padLeft(2, '0');
  return (
    days: clamped.inDays,
    hours: pad(clamped.inHours % 24),
    minutes: pad(clamped.inMinutes % 60),
    seconds: pad(clamped.inSeconds % 60),
  );
}
