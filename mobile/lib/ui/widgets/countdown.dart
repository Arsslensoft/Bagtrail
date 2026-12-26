import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'time_widgets.dart';

/// A live countdown to [target], as on a departure board: `2d 04:17:09`,
/// each digit rolling up as it changes and the colons blinking. Zero once
/// [target] has passed. Screen readers hear "2 days 04 hours 17 minutes".
///
/// The time comes from [NowBuilder], so it needs the app's `ProviderScope`
/// and tests can fix the clock.
class Countdown extends StatelessWidget {
  const Countdown({super.key, required this.target, this.size = 24, this.color, this.unitColor});

  final DateTime target;

  /// The digits' font size.
  final double size;

  /// The digits; the accent by default.
  final Color? color;

  /// The colons and the "d"; `text3` by default.
  final Color? unitColor;

  @override
  Widget build(BuildContext context) => NowBuilder(
    builder: (context, now) {
      final t = context.t;
      final c = context.c;
      final left = countdownParts(target.difference(now));
      final digits = t.mono(size: size, color: color ?? c.accent).copyWith(letterSpacing: -size * 0.02, height: 1.2);
      final unit = digits.copyWith(color: unitColor ?? c.text3);
      // Dim on odd seconds, as `lo-blink` does.
      final colon = Opacity(
        opacity: now.second.isEven ? 1 : 0.35,
        child: Text(':', style: unit),
      );
      return Semantics(
        label: '${left.days} days ${left.hours} hours ${left.minutes} minutes',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (left.days > 0) ...[_Rolling(text: '${left.days}', style: digits), Text('d ', style: unit.copyWith(fontSize: size * 0.66))],
            _Rolling(text: left.hours, style: digits),
            colon,
            _Rolling(text: left.minutes, style: digits),
            colon,
            _Rolling(text: left.seconds, style: digits),
          ],
        ),
      );
    },
  );
}

/// [text] with each character rolling up to its new value when it changes.
class _Rolling extends StatelessWidget {
  const _Rolling({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, char) in text.split('').indexed)
          ClipRect(
            child: AnimatedSwitcher(
              duration: reduced ? Duration.zero : const Duration(milliseconds: 380),
              switchInCurve: Motion.out,
              switchOutCurve: Motion.out,
              transitionBuilder: (child, animation) {
                final incoming = child.key == ValueKey('$i$char');
                final slide = Tween(begin: Offset(0, incoming ? 0.9 : -0.9), end: Offset.zero).animate(animation);
                return SlideTransition(
                  position: slide,
                  child: FadeTransition(opacity: animation, child: child),
                );
              },
              child: Text(char, key: ValueKey('$i$char'), style: style),
            ),
          ),
      ],
    );
  }
}
