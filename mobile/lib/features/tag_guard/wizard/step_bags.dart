import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../models/luggage.dart';
import '../../../ui/ui.dart';
import 'wizard_shell.dart';

/// Step 1: which bags go in the hold.
class StepBags extends StatelessWidget {
  const StepBags({super.key, required this.luggages, required this.selected, required this.onToggle});

  final List<Luggage> luggages;
  final List<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepIntro(
          title: 'Which bags are you checking in?',
          body: 'Start at home or at the hotel, once they are packed. Tap each bag going in the hold. You can record several at once, in any order.',
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            // Tiles at least 150 wide, as many to a row as fit.
            final columns = ((constraints.maxWidth + 10) / 160).floor().clamp(1, 4);
            final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, luggage) in luggages.indexed)
                  SizedBox(
                    width: width,
                    child: Rise(
                      index: i,
                      child: _BagTile(luggage: luggage, selected: selected.contains(luggage.id), onTap: () => onToggle(luggage.id)),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// A bag to pick: its glyph, name and how much is packed, with a round check that pops in.
class _BagTile extends StatelessWidget {
  const _BagTile({required this.luggage, required this.selected, required this.onTap});

  final Luggage luggage;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final count = luggage.products.length;
    void toggle() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      container: true,
      checked: selected,
      label: luggage.name,
      onTap: toggle,
      excludeSemantics: true,
      child: Pressable(
        onTap: toggle,
        haptic: false,
        scale: 0.96,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          decoration: BoxDecoration(
            color: selected ? c.tintOver(c.accent, 0.1) : c.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: selected ? c.accent : c.line, width: 1.5),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: c.accent.withValues(alpha: c.isDark ? 0.22 : 0.18),
                      blurRadius: 28,
                      spreadRadius: -12,
                      offset: const Offset(0, 12),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BagGlyph(color: hexColor(luggage.color), size: 40, wobble: selected),
                  const Spacer(),
                  _Check(on: selected),
                ],
              ),
              const SizedBox(height: 12),
              Text(luggage.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
              Text(
                '$count item${count == 1 ? '' : 's'} packed',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small.copyWith(color: c.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedScale(
      scale: on ? 1 : 0.85,
      duration: Motion.medium,
      curve: Motion.pop,
      child: AnimatedContainer(
        duration: Motion.medium,
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? c.accent : Colors.transparent,
          border: Border.all(color: on ? c.accent : c.lineStrong, width: 1.5),
        ),
        child: Center(
          child: AnimatedCheck(checked: on, size: 16, color: c.onAccent, strokeWidth: 2.2),
        ),
      ),
    );
  }
}
