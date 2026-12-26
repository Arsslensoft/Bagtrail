import 'package:flutter/material.dart';

import '../../ui/ui.dart';

/// Asks for the name of a product no database knew, sliding up from the
/// bottom with the keyboard. Resolves to the name typed, trimmed, or null
/// when the traveller cancels.
Future<String?> showOcrNameSheet(BuildContext context, {required String barcode}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => OcrNameSheet(barcode: barcode),
);

/// "Unknown Product": the barcode that wasn't found, and a field for its name.
class OcrNameSheet extends StatefulWidget {
  const OcrNameSheet({super.key, required this.barcode});

  final String barcode;

  @override
  State<OcrNameSheet> createState() => _OcrNameSheetState();
}

class _OcrNameSheetState extends State<OcrNameSheet> {
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _confirm() {
    final trimmed = _name.text.trim();
    if (trimmed.isNotEmpty) Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + (keyboard > 0 ? keyboard : MediaQuery.paddingOf(context).bottom)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.help_outline_rounded, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(header: true, container: true, child: Text('Unknown Product', style: t.headline)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              text: 'Barcode ',
              children: [
                TextSpan(
                  text: widget.barcode,
                  style: t.mono(size: 14, color: c.text),
                ),
                const TextSpan(text: ' was not found in the database. Enter a name to add it manually.'),
              ],
            ),
            style: t.small.copyWith(color: c.text2),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirm(),
            decoration: const InputDecoration(labelText: 'Product name'),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).pop()),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(label: 'Add Product', large: true, expand: true, onPressed: _name.text.trim().isEmpty ? null : _confirm),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
