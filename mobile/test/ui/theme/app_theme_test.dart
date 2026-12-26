import 'dart:math' as math;

import 'package:bagtrail/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The WCAG contrast ratio of [a] on [b], with [a] blended over [b] when translucent.
double contrast(Color a, Color b) {
  final top = Color.alphaBlend(a, b).computeLuminance();
  final bottom = b.computeLuminance();
  return (math.max(top, bottom) + 0.05) / (math.min(top, bottom) + 0.05);
}

/// The Capacitor app's `theme.test.ts`, against the Dart tokens. Its cases
/// on CSS variables, their rgb channels and `tint` don't apply: Dart holds
/// the colours themselves and fades them with `withValues(alpha:)`.
void main() {
  group('theme tokens', () {
    test('are all defined, in every scheme and accent', () {
      for (final brightness in Brightness.values) {
        for (final accent in Accent.values) {
          final theme = buildAppTheme(brightness, accent);
          final c = theme.extension<AppColors>();
          expect(c, isNotNull, reason: '$accent in ${brightness.name}');
          expect(theme.extension<AppText>(), isNotNull);
          expect(c!.brightness, brightness);
          expect(c.accent, brightness == Brightness.dark ? accent.dark.accent : accent.light.accent);
        }
      }
    });

    test('give the accent of the chosen scheme', () {
      expect(AppColors.of(Brightness.dark, Accent.violet).accent, const Color(0xFFB9A6FF));
      expect(AppColors.of(Brightness.light, Accent.blue).accent, const Color(0xFF1F64C8));
      expect(colorHex(AppColors.of(Brightness.light, Accent.blue).accent), '#1F64C8');
      expect(AppColors.of(Brightness.light, Accent.violet).bg, const Color(0xFFF2F3F6));
    });

    test('keep every accent readable as text and under its own ink', () {
      for (final brightness in Brightness.values) {
        for (final accent in Accent.values) {
          final c = AppColors.of(brightness, accent);
          expect(contrast(c.accent, c.bg), greaterThanOrEqualTo(4.5), reason: '${accent.name} on the ${brightness.name} page');
          expect(contrast(c.onAccent, c.accent), greaterThanOrEqualTo(4.5), reason: 'ink on ${accent.name} in ${brightness.name}');
        }
      }
    });

    test('read accent names as stored, and fall back for unknown ones', () {
      expect(Accent.fromName('teal'), Accent.teal);
      expect(Accent.fromName('graphite')!.label, 'Mono');
      expect(Accent.fromName('neon'), isNull);
      expect(Accent.fallback, Accent.violet);
    });
  });

  group('hexColor', () {
    test('reads a record colour, with or without its hash', () {
      expect(hexColor('#E8C77E'), const Color(0xFFE8C77E));
      expect(hexColor('7cc4ff'), const Color(0xFF7CC4FF));
      expect(hexColor('red'), const Color(0xFF9AA4B2));
      expect(colorHex(hexColor('#7cc4ff')), '#7CC4FF');
    });
  });

  group('hueInk', () {
    test('keeps a trip colour on dark and darkens it on light', () {
      const sand = Color(0xFFE8C77E);
      expect(AppColors.of(Brightness.dark, Accent.violet).hueInk(sand), sand);
      expect(contrast(AppColors.of(Brightness.light, Accent.violet).hueInk(sand), Colors.white), greaterThan(4));
    });
  });

  group('buildAppTheme', () {
    test('builds the Material colours from the tokens for the scheme and accent', () {
      final light = buildAppTheme(Brightness.light, Accent.teal);
      expect(light.brightness, Brightness.light);
      expect(light.colorScheme.primary, Accent.teal.light.accent);
      expect(light.colorScheme.onPrimary, const Color(0xFFFFFFFF));

      final dark = buildAppTheme(Brightness.dark, Accent.violet);
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, const Color(0xFF08090C));
    });
  });
}
