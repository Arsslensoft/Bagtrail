import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/ui.dart';
import '../checks.dart';
import '../models.dart';
import '../store.dart';
import 'details.dart';
import 'wizard_shell.dart';

/// Step 3, at home: the weight on a home scale, the numbered seal on the
/// zips and anything that tells a bag apart. Every field is optional. What
/// is typed is saved when the field is left, so nothing is lost if the
/// wizard is.
class StepDetails extends ConsumerStatefulWidget {
  const StepDetails({super.key, required this.tripId, required this.bags});

  final String tripId;
  final List<RecordedBag> bags;

  @override
  ConsumerState<StepDetails> createState() => _StepDetailsState();
}

class _StepDetailsState extends ConsumerState<StepDetails> {
  late final Map<String, Draft> _drafts = {for (final bag in widget.bags) bag.luggage.id: draftFor(bag)};
  final _fields = <String, _BagFields>{};

  GuardStore get _store => ref.read(guardStoreProvider);

  _BagFields _fieldsFor(RecordedBag bag) => _fields.putIfAbsent(bag.luggage.id, () {
    final draft = _drafts[bag.luggage.id] ?? draftFor(bag);
    final fields = _BagFields(draft);
    // Leaving a field saves the bag's draft.
    for (final node in fields.nodes) {
      node.addListener(() {
        if (!node.hasFocus) _save(bag.luggage.id);
      });
    }
    return fields;
  });

  @override
  void dispose() {
    for (final fields in _fields.values) {
      fields.dispose();
    }
    super.dispose();
  }

  RecordedBag? _bag(String id) => widget.bags.where((b) => b.luggage.id == id).firstOrNull;

  void _edit(String bagId, Draft Function(Draft draft) change) => setState(() => _drafts[bagId] = change(_drafts[bagId] ?? const Draft()));

  /// Saves what changed in a bag's draft.
  void _save(String bagId) {
    final draft = _drafts[bagId];
    if (!mounted || draft == null) return;
    final bag = RecordedBag(
      luggage: _bag(bagId)?.luggage ?? widget.bags.first.luggage,
      evidence: evidenceFor(_store.getGuardRecord(widget.tripId), bagId),
    );
    final changes = detailChanges(bag, draft);
    if (changes != null && !changes.isEmpty) _store.updateBagEvidence(widget.tripId, bagId, changes);
  }

  void _setClosure(String bagId, ClosureKind? closure) {
    final draft = (_drafts[bagId] ?? const Draft()).copyWith(closure: closure);
    _edit(bagId, (_) => draft);
    final bag = RecordedBag(luggage: _bag(bagId)!.luggage, evidence: evidenceFor(_store.getGuardRecord(widget.tripId), bagId));
    final changes = detailChanges(bag, draft);
    if (changes != null && changes.has('closure')) _store.updateBagEvidence(widget.tripId, bagId, BagDetails(closure: changes.closure));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepIntro(
          title: 'Details that tell your bags apart',
          body: 'All optional. A bag swapped in later rarely weighs the same, and a numbered zip tie shows whether anyone opened it.',
        ),
        for (final (i, bag) in widget.bags.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          Rise(
            index: i,
            child: _BagDetails(
              bag: bag,
              draft: _drafts[bag.luggage.id] ?? draftFor(bag),
              fields: _fieldsFor(bag),
              onEdit: (change) => _edit(bag.luggage.id, change),
              onClosure: (closure) => _setClosure(bag.luggage.id, closure),
            ),
          ),
        ],
      ],
    );
  }
}

/// A bag's text fields: their text and whether they are being typed in.
class _BagFields {
  _BagFields(Draft draft)
    : weight = TextEditingController(text: draft.weight),
      number = TextEditingController(text: draft.closureNumber),
      marks = TextEditingController(text: draft.marks);

  final TextEditingController weight;
  final TextEditingController number;
  final TextEditingController marks;
  final weightFocus = FocusNode();
  final numberFocus = FocusNode();
  final marksFocus = FocusNode();

  List<FocusNode> get nodes => [weightFocus, numberFocus, marksFocus];

  void dispose() {
    for (final controller in [weight, number, marks]) {
      controller.dispose();
    }
    for (final node in nodes) {
      node.dispose();
    }
  }
}

class _BagDetails extends StatelessWidget {
  const _BagDetails({required this.bag, required this.draft, required this.fields, required this.onEdit, required this.onClosure});

  final RecordedBag bag;
  final Draft draft;
  final _BagFields fields;
  final ValueChanged<Draft Function(Draft draft)> onEdit;
  final ValueChanged<ClosureKind?> onClosure;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final name = bag.luggage.name;
    final evidence = bag.evidence;
    final weight = parseWeight(draft.weight);
    final weightBad = weight != null && weight.isNaN;
    final hasSealPhoto = evidence.photos.any((p) => p.kind == PhotoKind.closure);
    void unfocus(PointerDownEvent _) => FocusManager.instance.primaryFocus?.unfocus();

    return StepCard(
      label: name,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BagGlyph(color: hexColor(bag.luggage.color), size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: fields.weight,
            focusNode: fields.weightFocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onChanged: (text) => onEdit((d) => d.copyWith(weight: text)),
            onTapOutside: unfocus,
            style: t.mono(size: 17, weight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: 'Weight of $name in kilograms',
              hintText: '23.4',
              prefixIcon: const Icon(Icons.scale_outlined),
              suffixText: 'kg',
              helperText: weightBad ? null : 'On your scale at home, if you have one.',
              errorText: weightBad ? 'Enter the weight in kilograms, for example 23.4.' : null,
            ),
          ),
          const SizedBox(height: 18),
          Text('Seal on the zips', style: t.smallStrong),
          const SizedBox(height: 8),
          SegmentedControl<ClosureKind?>(
            semanticLabel: 'Seal on $name',
            value: draft.closure,
            onChanged: onClosure,
            options: const [
              SegmentOption(null, 'None'),
              SegmentOption(ClosureKind.zipTie, 'Zip tie'),
              SegmentOption(ClosureKind.tape, 'Tape'),
              SegmentOption(ClosureKind.lock, 'Lock'),
            ],
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: draft.closure == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: fields.number,
                          focusNode: fields.numberFocus,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.done,
                          maxLength: 24,
                          onChanged: (text) => onEdit((d) => d.copyWith(closureNumber: text)),
                          onTapOutside: unfocus,
                          style: t.mono(size: 16, weight: FontWeight.w600),
                          decoration: InputDecoration(
                            labelText: 'Seal number on $name',
                            hintText: 'A1234567',
                            counterText: '',
                            helperText: hasSealPhoto
                                ? 'The number printed on the ${closureLabels[draft.closure]}.'
                                : 'The number printed on the ${closureLabels[draft.closure]}. Photograph it in the step before.',
                            helperMaxLines: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: fields.marks,
            focusNode: fields.marksFocus,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => onEdit((d) => d.copyWith(marks: text)),
            onTapOutside: unfocus,
            decoration: InputDecoration(
              labelText: 'How to recognise $name',
              hintText: 'Navy Samsonite, yellow ribbon on the handle, scratch on the front',
              helperText: 'How to recognise it: brand, colour, damage, what is tied to the handle.',
              helperMaxLines: 2,
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    );
  }
}
