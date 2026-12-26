import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';
import 'types.dart';

/// What the finder will read when they scan the tag. It starts from
/// [initial] when editing, else from [defaults], and pops with what the
/// owner entered, or null.
class FoundTagFormSheet extends StatefulWidget {
  const FoundTagFormSheet({super.key, this.initial, required this.defaults});

  /// Present when editing.
  final FoundTagFields? initial;
  final FoundTagFields defaults;

  @override
  State<FoundTagFormSheet> createState() => _FoundTagFormSheetState();
}

class _FoundTagFormSheetState extends State<FoundTagFormSheet> {
  late final FoundTagFields _start = widget.initial ?? widget.defaults;
  late final _label = TextEditingController(text: _start.label);
  late final _ownerName = TextEditingController(text: _start.ownerName);
  late final _phone = TextEditingController(text: _start.phone);
  late final _email = TextEditingController(text: _start.email);
  late final _note = TextEditingController(text: _start.note);

  /// Set once the owner tried to save: from then on, what is wrong shows as they type.
  bool _checked = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    // The note's helper counts its characters, and errors go as they are fixed.
    for (final field in [_label, _phone, _email, _note]) {
      field.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _ownerName.dispose();
    _phone.dispose();
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  FoundTagFields get _fields => FoundTagFields(
    label: _label.text.trim(),
    ownerName: _ownerName.text.trim(),
    phone: _phone.text.trim(),
    email: _email.text.trim(),
    note: _note.text.trim(),
  );

  String? _labelProblem(FoundTagFields fields) => fields.label.isEmpty ? 'Give the finder a way to recognise the bag.' : null;

  String? _phoneProblem(FoundTagFields fields) =>
      fields.hasContact ? phoneProblem(fields.phone) : 'Add a phone number or an email address, or nobody can reach you.';

  void _save() {
    final fields = _fields;
    if ([_labelProblem(fields), _phoneProblem(fields), emailProblem(fields.email)].any((problem) => problem != null)) {
      unawaited(HapticFeedback.lightImpact());
      setState(() => _checked = true);
      return;
    }
    Navigator.pop(context, fields);
  }

  @override
  Widget build(BuildContext context) {
    final fields = _fields;
    Widget? noCounter(BuildContext context, {required int currentLength, required bool isFocused, required int? maxLength}) => null;
    return AppSheet(
      title: _editing ? 'Edit if found tag' : 'New if found tag',
      subtitle: 'Anyone who scans the tag can read all of this, so put on it only what you would tell a stranger.',
      icon: Icons.sell_outlined,
      actions: [
        AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.pop(context)),
        AppButton(label: _editing ? 'Save' : 'Create tag', large: true, expand: true, onPressed: _save),
      ],
      children: [
        // Room for the first field's floating label.
        const SizedBox(height: 6),
        TextField(
          controller: _label,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: foundTagLimits.label,
          buildCounter: noCounter,
          decoration: InputDecoration(
            labelText: 'What the bag looks like',
            helperText: 'e.g. Black Samsonite with a yellow ribbon',
            errorText: _checked ? _labelProblem(fields) : null,
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _ownerName,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: foundTagLimits.ownerName,
          buildCounter: noCounter,
          decoration: const InputDecoration(labelText: 'Your first name (optional)'),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          textInputAction: TextInputAction.next,
          maxLength: foundTagLimits.phone,
          buildCounter: noCounter,
          decoration: InputDecoration(
            labelText: 'Phone number',
            helperText: 'With the country code, e.g. +44 7700 900123',
            errorText: _checked ? _phoneProblem(fields) : null,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          textInputAction: TextInputAction.next,
          maxLength: foundTagLimits.email,
          buildCounter: noCounter,
          decoration: InputDecoration(
            labelText: 'Email address',
            helperText: 'One of the two is enough',
            errorText: _checked ? emailProblem(fields.email) : null,
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          maxLength: foundTagLimits.note,
          buildCounter: noCounter,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(
            labelText: 'Note for the finder (optional)',
            helperText: 'e.g. Reward if returned · ${_note.text.length}/${foundTagLimits.note}',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}
