import 'package:flutter/widgets.dart';

/// The app's easing curves and timings, as `EASE` in `theme.ts`.
abstract final class Motion {
  /// Settles quickly, for entrances and most transitions.
  static const out = Cubic(.2, .8, .2, 1);

  /// Overshoots a little, for thumbs and toggles.
  static const spring = Cubic(.3, 1.3, .5, 1);

  /// Overshoots more, for badges and counters that pop in.
  static const pop = Cubic(.3, 1.6, .5, 1);

  /// For sheets and screens sliding in.
  static const sheet = Cubic(.2, .95, .25, 1.04);

  static const inOut = Cubic(.65, 0, .35, 1);

  /// Leaving: starts slow, ends fast.
  static const exit = Cubic(.4, 0, 1, 1);

  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 420);

  /// How long a staggered entrance takes ([rise]).
  static const rise = Duration(milliseconds: 620);

  /// The gap between items in a staggered entrance.
  static const stagger = Duration(milliseconds: 55);

  /// Whether the phone asks for less motion. Animations then jump to their end.
  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}
