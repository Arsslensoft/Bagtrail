import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';
import 'types.dart';

/// The most of one item a list holds.
const maxQuantity = 99;

/// What the traveller did in [ItemSheet].
sealed class ItemSheetResult {
  const ItemSheetResult();
}

/// Saved with these changes.
class ItemSaved extends ItemSheetResult {
  const ItemSaved({required this.name, required this.quantity, required this.category});

  final String name;
  final int quantity;
  final PackingCategory category;
}

/// Took the item off the list.
class ItemRemoved extends ItemSheetResult {
  const ItemRemoved();
}

/// Opens [ItemSheet] for [item]. Resolves to what was done, or null when
/// the sheet was closed without saving.
Future<ItemSheetResult?> showItemSheet(BuildContext context, {required PackingItem item}) =>
    showAppSheet<ItemSheetResult>(context, (_) => ItemSheet(item: item));

/// Changes a list item's name, quantity or section (`ItemSheet.tsx`).
class ItemSheet extends StatefulWidget {
  const ItemSheet({super.key, required this.item});

  final PackingItem item;

  @override
  State<ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<ItemSheet> {
  late final _name = TextEditingController(text: widget.item.name)..addListener(() => setState(() {}));
  late int _quantity = widget.item.quantity;
  late PackingCategory _category = widget.item.category;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, ItemSaved(name: name, quantity: _quantity, category: _category));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return AppSheet(
      title: 'Edit item',
      icon: Icons.edit_outlined,
      topActions: [
        CircleButton(
          icon: Icons.delete_outline_rounded,
          label: 'Remove',
          color: c.danger,
          onPressed: () {
            HapticFeedback.lightImpact();
            Navigator.pop(context, const ItemRemoved());
          },
        ),
      ],
      actions: [
        AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.pop(context)),
        AppButton(label: 'Save', large: true, expand: true, onPressed: _name.text.trim().isEmpty ? null : _save),
      ],
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 18),
        CountStepper(
          label: 'Quantity',
          value: _quantity,
          max: maxQuantity,
          fewerLabel: 'Fewer',
          moreLabel: 'More',
          onChanged: (value) => setState(() => _quantity = value),
        ),
        const SizedBox(height: 18),
        Text('Section', style: t.small.copyWith(color: c.text2)),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Section',
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final category in packingCategories)
                ToggleChip(selected: _category == category, label: category.label, onTap: () => setState(() => _category = category)),
            ],
          ),
        ),
      ],
    );
  }
}

/// A count with a button either side, like a list item's quantity or the
/// nights away: the number rolls up or down as it changes.
class CountStepper extends StatelessWidget {
  const CountStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.fewerLabel,
    required this.moreLabel,
    this.min = 1,
    this.max = maxQuantity,
    this.strong = false,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  /// Names the buttons for screen readers, like "Fewer nights".
  final String fewerLabel;
  final String moreLabel;
  final int min;
  final int max;

  /// Shows [label] in the body's bold weight, as a heading of its own.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: strong ? t.bodyStrong : t.small.copyWith(color: c.text2)),
        ),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: label,
          child: Container(
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: c.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleButton(
                  icon: Icons.remove_rounded,
                  label: fewerLabel,
                  flat: true,
                  onPressed: value <= min ? null : () => onChanged((value - 1).clamp(min, max)),
                ),
                SizedBox(
                  width: 40,
                  child: Semantics(
                    liveRegion: true,
                    child: _RollingNumber(value: value, style: t.mono(size: 18)),
                  ),
                ),
                CircleButton(
                  icon: Icons.add_rounded,
                  label: moreLabel,
                  flat: true,
                  onPressed: value >= max ? null : () => onChanged((value + 1).clamp(min, max)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A number that slides up when it grows and down when it shrinks.
class _RollingNumber extends StatefulWidget {
  const _RollingNumber({required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  State<_RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<_RollingNumber> {
  int _direction = 1;

  @override
  void didUpdateWidget(_RollingNumber old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _direction = widget.value > old.value ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
      switchInCurve: Motion.spring,
      switchOutCurve: Motion.exit,
      transitionBuilder: (child, animation) {
        final incoming = child.key == ValueKey(widget.value);
        final from = incoming ? 0.8 * _direction : -0.8 * _direction;
        return SlideTransition(
          position: Tween(begin: Offset(0, from), end: Offset.zero).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        );
      },
      child: Text('${widget.value}', key: ValueKey(widget.value), textAlign: TextAlign.center, style: widget.style),
    ),
  );
}
