import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';
import 'settings.dart';

/// Who the record goes to: only a name, for the message to greet. The app
/// and the address are picked in the share sheet. Asked once and kept for
/// every trip.
class ContactForm extends StatefulWidget {
  const ContactForm({super.key, this.initial, required this.onSave, this.onCancel});

  final TrustedContact? initial;
  final ValueChanged<TrustedContact> onSave;

  /// Shows a Cancel button that calls this.
  final VoidCallback? onCancel;

  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');

  /// Whether Save was tried without a name.
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() {
      if (_missing && _name.text.trim().isNotEmpty) setState(() => _missing = false);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      HapticFeedback.lightImpact();
      setState(() => _missing = true);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    widget.onSave(TrustedContact(name: name));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Trusted contact',
    explicitChildNodes: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Someone at home you trust, who keeps a copy in case your phone is lost or taken. The message with the record greets them by name; you pick how to send it each time.',
          style: context.t.small.copyWith(color: context.c.text2),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          inputFormatters: [LengthLimitingTextInputFormatter(60)],
          onSubmitted: (_) => _save(),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          decoration: InputDecoration(
            labelText: 'Their name',
            hintText: 'Maria Silva',
            prefixIcon: const Icon(Icons.person_outline_rounded),
            errorText: _missing ? 'Add their name.' : null,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.onCancel != null) ...[
              Expanded(
                child: AppButton.secondary(label: 'Cancel', expand: true, onPressed: widget.onCancel),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: 2,
              child: AppButton(label: 'Save contact', icon: Icons.check_rounded, expand: true, onPressed: _save),
            ),
          ],
        ),
      ],
    ),
  );
}
