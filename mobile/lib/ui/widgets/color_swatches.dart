import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/trip.dart';
import '../theme/app_theme.dart';

/// The trip and bag colours to pick from ([luggageColors]), as a radio
/// group under [label]. The chosen one pops up a little inside a ring of
/// its own colour, with a check mark, so it reads without telling hues apart.
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({super.key, required this.value, required this.onChanged, this.label = 'Color', this.options = luggageColors});

  /// The chosen colour, as `#RRGGBB`.
  final String value;
  final ValueChanged<String> onChanged;
  final String label;
  final List<HueOption> options;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(label, style: context.t.smallStrong.copyWith(color: c.textBody)),
        ),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          label: label,
          explicitChildNodes: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final swatches = [
                for (final option in options)
                  _Swatch(
                    option: option,
                    selected: option.hex.toUpperCase() == value.toUpperCase(),
                    onTap: () {
                      if (option.hex.toUpperCase() == value.toUpperCase()) return;
                      HapticFeedback.selectionClick();
                      onChanged(option.hex);
                    },
                  ),
              ];
              // One even row when they fit, as on a phone; otherwise as many rows as it takes.
              if (constraints.maxWidth >= options.length * 44 && constraints.maxWidth < options.length * 56) {
                return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: swatches);
              }
              return Wrap(spacing: 4, runSpacing: 4, children: swatches);
            },
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.option, required this.selected, required this.onTap});

  final HueOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hue = hexColor(option.hex);
    final check = ThemeData.estimateBrightnessForColor(hue) == Brightness.dark ? Colors.white : const Color(0xFF0B0D10);
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: option.label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // The ring, drawn in from a little inside the swatch so it seems to grow out of it.
              AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Motion.pop,
                width: selected ? 40 : 28,
                height: selected ? 40 : 28,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(selected ? 14 : 10),
                  border: Border.all(color: hue.withValues(alpha: selected ? 1 : 0), width: 2),
                ),
              ),
              AnimatedScale(
                scale: selected ? 1.0 : 0.94,
                duration: const Duration(milliseconds: 320),
                curve: Motion.pop,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: hue,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: selected
                        ? [BoxShadow(color: hue.withValues(alpha: 0.45), blurRadius: 14, spreadRadius: -4, offset: const Offset(0, 4))]
                        : null,
                  ),
                  child: AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 320),
                    curve: Motion.pop,
                    child: Icon(Icons.check_rounded, size: 18, color: check),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
