import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/ids.dart';
import '../../core/providers.dart';
import '../../ui/ui.dart';
import '../../utils/money.dart';
import 'claim.dart';
import 'claim_pdf.dart';
import 'claim_photos.dart';
import 'store.dart';
import 'types.dart';

/// Opens [ExpenseSheet] for a new cost, or to edit [expense].
Future<void> showExpenseSheet(BuildContext context, {required String luggageId, required String defaultCurrency, Expense? expense}) =>
    showAppSheet<void>(context, (_) => ExpenseSheet(luggageId: luggageId, expense: expense, defaultCurrency: defaultCurrency));

/// Something bought while the bag was missing, with its receipt
/// (`ExpenseSheet.tsx`). Saving or deleting closes the sheet.
class ExpenseSheet extends ConsumerStatefulWidget {
  const ExpenseSheet({super.key, required this.luggageId, required this.defaultCurrency, this.expense});

  final String luggageId;

  /// The cost to edit; a new one when absent.
  final Expense? expense;
  final String defaultCurrency;

  @override
  ConsumerState<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<ExpenseSheet> {
  late String _date = widget.expense?.date ?? localDate(ref.read(clockProvider)());
  late final _description = TextEditingController(text: widget.expense?.description ?? '');
  late ExpenseCategory _category = widget.expense?.category ?? ExpenseCategory.toiletries;
  late final _amount = TextEditingController(text: widget.expense == null ? '' : _amountText(widget.expense!.amount));
  late String _currency = widget.expense?.currency ?? widget.defaultCurrency;
  late String? _receiptPhotoId = widget.expense?.receiptPhotoId;
  String? _error;
  bool _tried = false;

  /// `7.4`, not `7.40` or `7.4000001`, as JavaScript's `String(amount)` writes it.
  static String _amountText(double amount) => amount == amount.roundToDouble() ? '${amount.round()}' : '$amount';

  ClaimPackStore get _store => ref.read(claimPackStoreProvider);

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  ({bool description, bool amount, bool date, bool currency}) get _invalid {
    final amount = parseAmount(_amount.text, currency: _currency);
    return (
      description: _description.text.trim().isEmpty,
      amount: amount == null || amount.isNaN,
      date: _date.isEmpty,
      currency: !isCurrencyCode(_currency),
    );
  }

  void _save() {
    setState(() => _tried = true);
    final invalid = _invalid;
    if (invalid.description || invalid.amount || invalid.date || invalid.currency) {
      unawaited(HapticFeedback.heavyImpact());
      return;
    }
    final expense = widget.expense;
    _store.saveExpense(
      widget.luggageId,
      Expense(
        id: expense?.id ?? generateId(),
        date: _date,
        description: _description.text.trim(),
        category: _category,
        amount: parseAmount(_amount.text, currency: _currency)!,
        currency: _currency,
        receiptPhotoId: _receiptPhotoId,
      ),
    );
    final old = expense?.receiptPhotoId;
    if (old != null && old != _receiptPhotoId) unawaited(_store.photos.delete([old]));
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop(context);
  }

  /// Deletes the cost with an Undo, and its receipt's file only once Undo
  /// is no longer on offer.
  void _delete() {
    final expense = widget.expense;
    if (expense == null) return;
    final store = _store;
    final luggageId = widget.luggageId;
    removeWithUndo(
      context,
      message: 'Deleted ${expense.description}',
      remove: () => store.removeExpense(luggageId, expense.id),
      undo: () => store.saveExpense(luggageId, expense),
      expire: () {
        if (expense.receiptPhotoId case final receipt?) unawaited(store.photos.delete([receipt]));
      },
    );
    Navigator.pop(context);
  }

  void _keepReceipt(String id) {
    if (!mounted) return;
    // A replaced receipt that was never saved with the cost can go straight away.
    final previous = _receiptPhotoId;
    if (previous != null && previous != widget.expense?.receiptPhotoId) unawaited(_store.photos.delete([previous]));
    setState(() {
      _error = null;
      _receiptPhotoId = id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final invalid = _invalid;
    final currencies = [if (!commonCurrencies.contains(_currency)) _currency, ...commonCurrencies];
    final receipt = _receiptPhotoId;
    return AppSheet(
      title: widget.expense != null ? 'Edit cost' : 'Add a cost',
      subtitle: 'Something you had to buy while the bag was missing',
      icon: Icons.receipt_long_outlined,
      topActions: [
        if (widget.expense != null) CircleButton(icon: Icons.delete_outline_rounded, label: 'Delete', color: c.danger, onPressed: _delete),
      ],
      actions: [AppButton(label: 'Save', large: true, expand: true, onPressed: _save)],
      children: [
        if (_error case final error?) ...[
          Notice(message: error, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _description,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'What you bought',
            hintText: 'Toothbrush, toothpaste, a shirt',
            error: _tried && invalid.description ? const SizedBox.shrink() : null,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClaimDateField(
                label: 'Date',
                value: _date,
                error: _tried && invalid.date,
                onChanged: (date) => setState(() => _date = date ?? ''),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<ExpenseCategory>(
                initialValue: _category,
                isExpanded: true,
                borderRadius: BorderRadius.circular(16),
                style: context.t.body.copyWith(color: context.c.text),
                decoration: const InputDecoration(labelText: 'Kind'),
                items: [
                  for (final MapEntry(key: category, value: label) in expenseLabels.entries)
                    DropdownMenuItem(value: category, child: Text(label)),
                ],
                onChanged: (category) => setState(() => _category = category ?? _category),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                style: context.t.mono(size: 16, weight: FontWeight.w500),
                decoration: InputDecoration(labelText: 'Amount', errorText: _tried && invalid.amount ? 'Enter the amount paid.' : null),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 116,
              child: DropdownButtonFormField<String>(
                initialValue: _currency,
                isExpanded: true,
                menuMaxHeight: 320,
                borderRadius: BorderRadius.circular(16),
                decoration: const InputDecoration(labelText: 'Currency'),
                items: [
                  for (final code in currencies)
                    DropdownMenuItem(
                      value: code,
                      child: Text(code, style: context.t.mono(size: 15, weight: FontWeight.w500)),
                    ),
                ],
                onChanged: (code) => setState(() => _currency = code ?? _currency),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            if (receipt != null) ...[ClaimPhoto(key: ValueKey(receipt), id: receipt, alt: 'Receipt'), const SizedBox(width: 12)],
            Flexible(
              child: TakeClaimPhotoButton(
                label: receipt != null ? 'Replace receipt' : 'Photo of the receipt',
                onPhoto: _keepReceipt,
                onError: (message) {
                  if (mounted) setState(() => _error = message);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A date the traveller picks from a calendar, kept as `YYYY-MM-DD`, and
/// shown in the phone's own format; [clearable] adds a button to empty it.
class ClaimDateField extends ConsumerWidget {
  const ClaimDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.clearable = false,
    this.error = false,
  });

  final String label;

  /// `YYYY-MM-DD`, or null or empty when unset.
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool clearable;
  final bool error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final date = value == null || value!.isEmpty ? null : DateTime.tryParse(value!);
    final shown = date == null ? '' : DateFormat.yMMMd().format(date);

    Future<void> pick() async {
      final today = ref.read(clockProvider)().toLocal();
      final picked = await showDatePicker(
        context: context,
        initialDate: date ?? today,
        firstDate: DateTime(2000),
        lastDate: DateTime(today.year + 3),
        helpText: label,
      );
      if (picked != null) onChanged(localDate(picked));
    }

    return Semantics(
      container: true,
      button: true,
      label: label,
      value: shown,
      onTap: pick,
      customSemanticsActions: clearable && date != null ? {CustomSemanticsAction(label: 'Clear $label'): () => onChanged(null)} : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: pick,
        child: InputDecorator(
          isEmpty: date == null,
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            error: error ? const SizedBox.shrink() : null,
            suffixIcon: clearable && date != null
                ? CircleButton(
                    icon: Icons.close_rounded,
                    label: 'Clear $label',
                    flat: true,
                    color: c.text3,
                    onPressed: () => onChanged(null),
                  )
                : Icon(Icons.calendar_today_outlined, size: 18, color: c.text3),
          ),
          child: Text(shown.isEmpty ? 'Pick a date' : shown, style: context.t.body.copyWith(color: shown.isEmpty ? c.textMuted : c.text)),
        ),
      ),
    );
  }
}
