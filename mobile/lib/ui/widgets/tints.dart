import 'package:flutter/widgets.dart';

import '../theme/app_theme.dart';

/// Colours for text and icons on tinted fills, worked out from the tokens.
extension TintInk on AppColors {
  /// Accent-coloured text on an accent tint, like a selected chip or a
  /// "Departs in" pill. On light, the accent over its own 14% tint falls
  /// just short of 4.5:1 for some accents, so it takes the deeper hover
  /// tone there.
  Color get accentText => isDark ? accent : accentHover;

  /// [hue] faded to [amount] and laid over [on] (the surface by default):
  /// a solid tint whose contrast can be checked.
  Color tintOver(Color hue, double amount, {Color? on}) => Color.alphaBlend(hue.withValues(alpha: amount), on ?? surface);
}
