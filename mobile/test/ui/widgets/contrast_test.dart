import 'dart:math' as math;

import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The WCAG contrast ratio of [ink] on [ground], each blended over the one under it when translucent.
double contrast(Color ink, Color ground) {
  final top = Color.alphaBlend(ink, ground).computeLuminance();
  final bottom = ground.computeLuminance();
  return (math.max(top, bottom) + 0.05) / (math.min(top, bottom) + 0.05);
}

/// The text and background pairs the shared widgets paint, in both schemes
/// and every accent: body text needs 4.5:1.
void main() {
  for (final brightness in Brightness.values) {
    for (final accent in Accent.values) {
      final c = AppColors.of(brightness, accent);
      final scheme = '${brightness.name} ${accent.name}';

      test('text the widgets set is readable, $scheme', () {
        final pairs = <String, (Color, Color)>{
          'secondary text on a card': (c.text2, c.surface),
          'tertiary text on a card': (c.text3, c.surface),
          'tertiary text on the page': (c.text3, c.bg),
          'body text on a card': (c.textBody, c.surface),
          'a link card status that warns': (c.warn, c.surface),
          'danger text on a card': (c.danger, c.surface),
          'accent text on the page': (c.accent, c.bg),
          'accent text on a card': (c.accent, c.surface),
          'an accent chip': (c.accentText, c.tintOver(c.accent, 0.14)),
          'an unselected chip': (c.text2, c.surface2),
          'a selected filter chip': (c.onText, c.text),
          'a swipe action': (c.text, c.surface2),
          'a destructive swipe action': (c.onDanger, c.dangerSolid),
          'a destructive menu entry': (c.danger, Color.alphaBlend(c.menu, c.surface)),
          'the snackbar': (c.onText, c.text),
          'the Undo button': (c.text, c.onText),
          'a danger stat tile': (c.danger, Color.alphaBlend(c.dangerSolid.withValues(alpha: 0.08), c.surface)),
          'an accent pill on the page': (c.accentText, c.tintOver(c.accent, 0.14, on: c.bg)),
          'a split flap letter': (c.text, c.surface2),
          'step progress label': (c.text3, c.bg),
        };
        for (final tone in ['error', 'warning', 'info', 'default']) {
          final t = customsTone(c, tone);
          pairs['a $tone customs chip'] = (t.fg, t.bg);
        }
        for (final (name, solid, ink) in [
          ('info', c.infoSolid, c.info),
          ('success', c.success, c.success),
          ('warning', c.warnSolid, c.warn),
          ('error', c.dangerSolid, c.danger),
        ]) {
          final ground = Color.alphaBlend(solid.withValues(alpha: c.isDark ? 0.1 : 0.09), c.surface);
          pairs['an $name notice'] = (c.textBody, ground);
          pairs['an $name notice icon'] = (ink, ground);
        }
        final failing = {
          for (final MapEntry(key: name, value: (ink, ground)) in pairs.entries)
            if (contrast(ink, ground) < 4.5) name: contrast(ink, ground).toStringAsFixed(2),
        };
        expect(failing, isEmpty, reason: 'below 4.5:1 in $scheme');
      });
    }
  }
}
