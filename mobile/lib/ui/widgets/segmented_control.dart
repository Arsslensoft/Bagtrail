import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

class SegmentOption<T> {
  const SegmentOption(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// A pill switcher whose thumb springs to the chosen segment.
class SegmentedControl<T> extends StatelessWidget {
  const SegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 44,
    this.semanticLabel,
  });

  final List<SegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;
  final String? semanticLabel;

  void _pick(T picked) {
    if (picked == value) return;
    HapticFeedback.selectionClick();
    onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final index = options.indexWhere((o) => o.value == value).clamp(0, options.length - 1);
    return Semantics(
      label: semanticLabel,
      container: true,
      child: Container(
        height: height,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.ink.withValues(alpha: 0.06)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / options.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 380),
                  curve: Motion.spring,
                  left: index * width,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: Container(
                    decoration: BoxDecoration(
                      color: c.thumb,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [BoxShadow(color: c.shadowSoft, blurRadius: 16, spreadRadius: -6, offset: const Offset(0, 6))],
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Row(
                    children: [
                      for (final option in options)
                        Expanded(
                          child: Semantics(
                            container: true,
                            selected: option.value == value,
                            button: true,
                            label: option.label,
                            // The node replaces the segment's own, so it carries the tap that screen readers press.
                            onTap: () => _pick(option.value),
                            excludeSemantics: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _pick(option.value),
                              child: AnimatedDefaultTextStyle(
                                duration: Motion.medium,
                                style: TextStyle(
                                  fontFamily: uiFont,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: option.value == value ? c.text : c.text3,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (option.icon != null) ...[
                                      Icon(option.icon, size: 18, color: option.value == value ? c.text : c.text3),
                                      const SizedBox(width: 6),
                                    ],
                                    Flexible(child: Text(option.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
