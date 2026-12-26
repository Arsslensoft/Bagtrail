import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';

/// Opens the bag form over the page: a new bag in [tripId], or [existing]
/// to edit. Saves it, and resolves to the saved bag, or null when cancelled.
Future<Luggage?> showLuggageSheet(BuildContext context, {required String tripId, Luggage? existing}) =>
    showAppSheet<Luggage>(context, (_) => LuggageSheet(tripId: tripId, existing: existing));

/// The bag form: its name, a line about it, and its colour, with the bag
/// drawn in that colour wobbling as it changes. The Capacitor app's
/// `CreateLuggageDialog`.
class LuggageSheet extends ConsumerStatefulWidget {
  const LuggageSheet({super.key, required this.tripId, this.existing});

  final String tripId;
  final Luggage? existing;

  @override
  ConsumerState<LuggageSheet> createState() => _LuggageSheetState();
}

class _LuggageSheetState extends ConsumerState<LuggageSheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _description = TextEditingController(text: widget.existing?.description ?? '');
  late String _color = widget.existing?.color ?? luggageColors[0].hex;
  String? _nameError;

  bool get _editing => widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Name is required');
      return;
    }
    final description = _description.text.trim().isEmpty ? null : _description.text.trim();
    final repository = ref.read(tripsRepositoryProvider);
    final existing = widget.existing;
    final luggage = existing == null
        ? repository.createLuggage(tripId: widget.tripId, name: name, description: description, color: _color)
        : repository.updateLuggage(existing.id, (bag) => bag.copyWith(name: name, description: description, color: _color));
    unawaited(HapticFeedback.lightImpact());
    Navigator.of(context).pop(luggage);
  }

  @override
  Widget build(BuildContext context) {
    Widget gap(Widget child, {double bottom = 18}) => Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: child,
    );
    return AppSheet(
      title: _editing ? 'Edit bag' : 'New bag',
      subtitle: _editing ? null : 'A suitcase, backpack or tote you pack for this trip',
      icon: Icons.luggage_outlined,
      actions: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop()),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: AppButton(label: _editing ? 'Save changes' : 'Create', large: true, expand: true, onPressed: _save),
            ),
          ],
        ),
      ],
      children: [
        gap(Center(child: BagGlyph(color: hexColor(_color), size: 64, wobble: true)), bottom: 22),
        gap(
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onChanged: (text) {
              if (text.trim().isNotEmpty && _nameError != null) setState(() => _nameError = null);
            },
            decoration: InputDecoration(labelText: 'Name', hintText: 'e.g. Cabin roller', errorText: _nameError),
          ),
        ),
        gap(
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Description (optional)', hintText: 'e.g. Toiletries and chargers'),
          ),
          bottom: 22,
        ),
        ColorSwatches(value: _color, onChanged: (color) => setState(() => _color = color)),
      ],
    );
  }
}
