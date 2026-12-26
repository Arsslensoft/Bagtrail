import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/item_photos.dart';
import '../../utils/money.dart';
import '../../utils/share_file.dart';
import '../luggage/item_details_sheet.dart';
import 'claim.dart';
import 'claim_pack_card.dart';
import 'claim_pdf.dart';
import 'claim_photos.dart';
import 'expense_sheet.dart';
import 'export_claim.dart';
import 'store.dart';
import 'types.dart';

/// The choices of what happened, "All fine" first.
const _statuses = <ClaimStatus?>[null, ClaimStatus.delayed, ClaimStatus.lost, ClaimStatus.damaged];

/// How long after the last key press what was typed in a field is saved.
const _saveAfter = Duration(milliseconds: 500);

/// What a claim for this bag needs if the airline delays, loses or damages
/// it, filled in before the trip, and the PDF for the airline's claim form
/// on the day.
class ClaimPackPage extends ConsumerStatefulWidget {
  const ClaimPackPage({super.key, required this.tripId, required this.luggageId});

  final String tripId;
  final String luggageId;

  @override
  ConsumerState<ClaimPackPage> createState() => _ClaimPackPageState();
}

class _ClaimPackPageState extends ConsumerState<ClaimPackPage> {
  bool _exporting = false;

  /// Whether the PDF holds the boarding pass's booking reference.
  bool _withBookingReference = true;

  /// The fields of what happened, which may hold text not saved yet.
  var _fields = GlobalKey<_IncidentFieldsState>();

  String get _luggageId => widget.luggageId;
  ClaimPackStore get _store => ref.read(claimPackStoreProvider);

  @override
  void didUpdateWidget(ClaimPackPage old) {
    super.didUpdateWidget(old);
    // Another bag's fields start from its own claim.
    if (old.luggageId != widget.luggageId) _fields = GlobalKey();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.luggage(widget.tripId, _luggageId));
    }
  }

  void _message(String text) {
    if (mounted) showAppSnack(context, text);
  }

  Future<void> _export(Trip? trip, Luggage luggage, Rect? origin) async {
    // What is still being typed goes in the PDF too, so it is saved first and
    // the claim read again, rather than taken from the last build.
    FocusScope.of(context).unfocus();
    _fields.currentState?.save();
    final record = _store.getClaimRecord(_luggageId);
    setState(() => _exporting = true);
    try {
      final result = await ref
          .read(claimExporterProvider)
          .exportClaim(trip, luggage, record, origin: origin, bookingReference: _withBookingReference);
      if (result == ShareResult.shared) unawaited(HapticFeedback.mediumImpact());
    } catch (_) {
      _message('Could not create the claim PDF.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// Takes the photo off the claim with an Undo, and deletes its file only
  /// once Undo is no longer on offer: it may be all that shows what was in
  /// the bag.
  void _removePackedPhoto(String id) {
    final store = _store;
    // Kept, since the page may be gone by the time the file goes.
    final container = ProviderScope.containerOf(context, listen: false);
    final index = store.getClaimRecord(_luggageId).packedPhotoIds.indexOf(id);
    removeWithUndo(
      context,
      message: 'Removed the packed bag photo',
      remove: () => store.removePackedPhoto(_luggageId, id),
      undo: () => store.addPackedPhoto(_luggageId, id, index: index),
      expire: () {
        unawaited(store.photos.delete([id]));
        container.invalidate(claimPhotoProvider(id));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final luggage = ref.watch(luggageProvider(_luggageId));
    if (luggage == null) {
      return AppPage(
        onBack: _back,
        children: [
          const SizedBox(height: 16),
          Notice(
            message: 'Bag not found.',
            tone: NoticeTone.error,
            actionLabel: 'Go back',
            onAction: () => context.go(Routes.trip(widget.tripId)),
          ),
        ],
      );
    }

    final c = context.c;
    final t = context.t;
    final trip = ref.watch(tripProvider(widget.tripId));
    final record = ref.watch(claimRecordProvider(_luggageId));
    final currency = defaultCurrency(ref.watch(luggagesProvider));
    final today = localDate(ref.watch(clockProvider)());
    final valuation = valueItems(luggage.products);
    final readiness = claimReadiness(luggage, record, hasTag: (luggage.baggageTag ?? '').isNotEmpty);
    final deadlines = claimDeadlines(record, trip, today: today, phone: ref.watch(phoneZoneProvider));
    final status = record.status;
    final showCosts = status == ClaimStatus.delayed || status == ClaimStatus.lost || record.expenses.isNotEmpty;
    final passenger = claimPassenger(luggage);

    return AppPage(
      onBack: _back,
      glow: hexColor(luggage.color),
      dock: Dock(
        children: [
          Expanded(
            child: Builder(
              builder: (button) => AppButton(
                label: 'Create claim PDF',
                icon: Icons.picture_as_pdf_outlined,
                large: true,
                expand: true,
                busy: _exporting,
                onPressed: () => _export(trip, luggage, shareOrigin(button)),
              ),
            ),
          ),
        ],
      ),
      children: [
        ToolHeader(
          icon: Icons.receipt_long_outlined,
          title: 'Claim pack',
          subtitle: [luggage.name, ?trip?.name].join(' · '),
          heroTag: claimPackHeroTag(_luggageId),
        ),
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: Text(
            'If the airline delays, loses or damages this bag, this pack holds what the claim needs: what was in it, what it was worth, and '
            "what you had to buy meanwhile. Fill it in before you fly; on the day, one tap makes the PDF to attach to the airline's claim form.",
            style: t.small.copyWith(color: c.text2),
          ),
        ),
        const SizedBox(height: 20),
        _Section(
          index: 3,
          title: 'What happened',
          children: [
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: 'Bag status',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in _statuses)
                    ToggleChip(
                      style: ToggleChipStyle.solid,
                      selected: status == option,
                      label: option == null ? 'All fine' : statusLabels[option]!,
                      onTap: () => _store.updateClaim(_luggageId, status: option),
                    ),
                ],
              ),
            ),
            _Grow(
              child: status == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: _IncidentFields(key: _fields, luggageId: _luggageId, record: record),
                    ),
            ),
            if (deadlines.isNotEmpty) ...[const SizedBox(height: 18), _Timeline(deadlines: deadlines)],
          ],
        ),
        _Section(
          index: 4,
          title: 'Ready for a claim',
          trailing: ProgressRing.count(
            done: readiness.where((r) => r.done).length,
            total: readiness.length,
            size: 52,
            strokeWidth: 5,
            semanticLabel: 'Ready',
          ),
          children: [
            for (final item in readiness)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    _DoneMark(done: item.done),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(item.label, style: t.small.copyWith(color: item.done ? c.text : c.text2)),
                    ),
                  ],
                ),
              ),
          ],
        ),
        _Section(
          index: 5,
          title: 'Contents',
          hint: 'Tap an item to add what it cost, when you bought it, and a photo of it or its receipt.',
          children: [
            if (luggage.products.isEmpty)
              Text('Nothing is listed in this bag yet. Scan or snap what you pack first.', style: t.small.copyWith(color: c.text3))
            else ...[
              for (final product in luggage.products)
                _ItemRow(
                  key: ValueKey(product.id),
                  product: product,
                  onOpen: () => showItemDetailsSheet(context, luggageId: luggage.id, productId: product.id),
                ),
              _Totals(
                totals: valuation.totals,
                note: valuation.unvalued.isEmpty
                    ? null
                    : '${valuation.unvalued.length} item${valuation.unvalued.length == 1 ? '' : 's'} without a value',
              ),
            ],
          ],
        ),
        _Section(
          index: 6,
          title: 'The packed bag',
          hint: 'A photo of the open bag, packed, shows what was in it and that it was full.',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final id in record.packedPhotoIds)
                  ClaimPhoto(key: ValueKey(id), id: id, alt: 'Packed bag photo', onRemove: () => _removePackedPhoto(id)),
                TakeClaimPhotoButton(
                  label: 'Photo of the packed bag',
                  onPhoto: (id) => _store.addPackedPhoto(_luggageId, id),
                  onError: _message,
                ),
              ],
            ),
          ],
        ),
        if (showCosts)
          _Section(
            index: 7,
            title: 'Costs while it was missing',
            hint: 'Keep every receipt. Airlines refund reasonable essentials bought while the bag was delayed.',
            children: [
              if (record.expenses.isNotEmpty) ...[
                for (final expense in record.expenses)
                  _ExpenseRow(
                    key: ValueKey(expense.id),
                    expense: expense,
                    onOpen: () => showExpenseSheet(context, luggageId: _luggageId, expense: expense, defaultCurrency: currency),
                  ),
                _Totals(totals: totalsByCurrency([for (final e in record.expenses) (amount: e.amount, currency: e.currency)])),
                const SizedBox(height: 12),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton.secondary(
                  label: 'Add a cost',
                  icon: Icons.add_rounded,
                  onPressed: () => showExpenseSheet(context, luggageId: _luggageId, defaultCurrency: currency),
                ),
              ),
            ],
          ),
        if (passenger != null)
          _PassengerDetails(
            passenger: passenger,
            withBookingReference: _withBookingReference,
            onBookingReference: (on) => setState(() => _withBookingReference = on),
          ),
        Rise(
          index: 9,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              'Under the Montreal Convention, an airline pays up to ${NumberFormat.decimalPattern('en').format(montrealLimitSdr)} SDR '
              '(roughly US\$2,000) per passenger for lost, damaged or delayed baggage, more if you declared a higher value at check-in. '
              'It takes the age of items into account, so purchase dates and receipts count.',
              style: t.caption.copyWith(color: c.text3),
            ),
          ),
        ),
      ],
    );
  }
}

/// The passenger's own details the PDF takes from the boarding pass, which
/// the page shows nowhere else, said before the PDF is shared; the booking
/// reference can be left out.
class _PassengerDetails extends StatelessWidget {
  const _PassengerDetails({required this.passenger, required this.withBookingReference, required this.onBookingReference});

  final ClaimPassenger passenger;
  final bool withBookingReference;
  final ValueChanged<bool> onBookingReference;

  @override
  Widget build(BuildContext context) {
    final (:name, :bookingReference, :seat) = passenger;
    final details = [if (name != null) 'Name: $name', if (seat != null) 'Seat: $seat'];
    if (details.isEmpty && bookingReference == null) return const SizedBox.shrink();
    return _Section(
      index: 8,
      title: 'Also in the PDF',
      hint: 'From the boarding pass in this bag.',
      children: [
        if (details.isNotEmpty) Text(details.join(' · '), style: context.t.small),
        if (bookingReference != null)
          SwitchRow(
            title: 'Booking reference $bookingReference',
            subtitle: 'Airlines ask for it to find your booking',
            value: withBookingReference,
            onChanged: onBookingReference,
          ),
      ],
    );
  }
}

/// Eases its height as fields come and go; at once when the phone asks for less motion.
class _Grow extends StatelessWidget {
  const _Grow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : AnimatedSize(duration: Motion.medium, curve: Motion.out, alignment: Alignment.topCenter, child: child);
}

/// A part of the pack, like "Contents", in a card, with what is on its right.
class _Section extends StatelessWidget {
  const _Section({required this.index, required this.title, required this.children, this.hint, this.trailing});

  final int index;
  final String title;
  final String? hint;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Rise(
        index: index,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: title,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(header: true, child: Text(title, style: t.section)),
                          if (hint != null) ...[const SizedBox(height: 2), Text(hint!, style: t.caption.copyWith(color: c.text2))],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 12), trailing!],
                  ],
                ),
                const SizedBox(height: 14),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Done or still to do, for a line of "Ready for a claim".
class _DoneMark extends StatelessWidget {
  const _DoneMark({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: done ? 'Done' : 'To do',
      child: AnimatedContainer(
        duration: Motion.medium,
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? c.success : c.surface.withValues(alpha: 0),
          border: Border.all(color: done ? c.success : c.lineStrong, width: 1.5),
        ),
        child: AnimatedCheck(checked: done, drawIn: false, size: 17, color: c.onSuccess, strokeWidth: 2),
      ),
    );
  }
}

/// What to do by when, in order, as a timeline: a dot for each step, amber
/// when it is due or past.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.deadlines});

  final List<Deadline> deadlines;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      children: [
        for (final (i, deadline) in deadlines.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 22,
                  child: Column(
                    children: [
                      const SizedBox(height: 3),
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (deadline.urgent ? c.warnSolid : c.infoSolid).withValues(alpha: 0.2),
                          border: Border.all(color: deadline.urgent ? c.warnSolid : c.infoSolid, width: 2),
                        ),
                      ),
                      if (i < deadlines.length - 1)
                        Expanded(
                          child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 4), color: c.lineStrong),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: i < deadlines.length - 1 ? 16 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${deadline.title}${deadline.date != null ? ' by ${deadline.date}' : ''}',
                          style: t.smallStrong.copyWith(color: deadline.urgent ? c.warn : c.text),
                        ),
                        const SizedBox(height: 2),
                        Text(deadline.detail, style: t.caption.copyWith(color: c.text2)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The details the airline asks for. What is typed is saved a moment after
/// the traveller stops typing, and at once when they leave the field, when
/// the app goes to the background and before the PDF is made.
class _IncidentFields extends ConsumerStatefulWidget {
  const _IncidentFields({super.key, required this.luggageId, required this.record});

  final String luggageId;
  final ClaimRecord record;

  @override
  ConsumerState<_IncidentFields> createState() => _IncidentFieldsState();
}

class _IncidentFieldsState extends ConsumerState<_IncidentFields> with WidgetsBindingObserver {
  late final _fileReference = TextEditingController(text: widget.record.fileReference ?? '');
  late final _deliveryAddress = TextEditingController(text: widget.record.deliveryAddress ?? '');
  late final _notes = TextEditingController(text: widget.record.notes ?? '');

  // Kept rather than read through ref each time, since what dispose leaves
  // to save is saved after ref can no longer be used.
  late final ClaimPackStore _store;

  /// What was typed in each field since it was last saved, trimmed, or null
  /// once emptied, by the write that saves that field.
  final _unsaved = <void Function(String?), String?>{};
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _store = ref.read(claimPackStoreProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The phone may end the app once it is in the background, without a word.
    if (state != AppLifecycleState.resumed) save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    // Saved once this frame is over: a write now would rebuild the page while
    // the widget tree is locked.
    if (_unsaved.isNotEmpty) scheduleMicrotask(save);
    _fileReference.dispose();
    _deliveryAddress.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _saveFileReference(String? text) => _store.updateClaim(widget.luggageId, fileReference: text);
  void _saveDeliveryAddress(String? text) => _store.updateClaim(widget.luggageId, deliveryAddress: text);
  void _saveNotes(String? text) => _store.updateClaim(widget.luggageId, notes: text);

  /// Keeps [text] to save with [saveField] once the typing pauses.
  void _typed(void Function(String?) saveField, String text) {
    final trimmed = text.trim();
    _unsaved[saveField] = trimmed.isEmpty ? null : trimmed;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveAfter, save);
  }

  /// Saves what was typed and is not saved yet.
  void save() {
    _saveTimer?.cancel();
    final unsaved = {..._unsaved};
    _unsaved.clear();
    unsaved.forEach((saveField, text) => saveField(text));
  }

  /// Saves what was typed when the field inside loses focus.
  Widget _onLeave(Widget field) => Focus(
    skipTraversal: true,
    canRequestFocus: false,
    onFocusChange: (focused) {
      if (!focused) save();
    },
    child: field,
  );

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _onLeave(
          TextField(
            controller: _fileReference,
            onChanged: (text) => _typed(_saveFileReference, text),
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            inputFormatters: [TextInputFormatter.withFunction((old, value) => value.copyWith(text: value.text.toUpperCase()))],
            style: context.t.mono(size: 16, weight: FontWeight.w500),
            decoration: const InputDecoration(
              labelText: 'Airline file reference',
              hintText: 'LHRBA12345',
              helperText: 'On the Property Irregularity Report (PIR) the baggage desk gives you.',
              helperMaxLines: 3,
            ),
          ),
        ),
        const SizedBox(height: 14),
        ClaimDateField(
          label: 'Reported on',
          value: record.reportedOn,
          clearable: true,
          onChanged: (date) => _store.updateClaim(widget.luggageId, reportedOn: date),
        ),
        if (record.status != ClaimStatus.lost) ...[
          const SizedBox(height: 14),
          ClaimDateField(
            label: 'Bag handed back on',
            value: record.receivedOn,
            clearable: true,
            onChanged: (date) => _store.updateClaim(widget.luggageId, receivedOn: date),
          ),
        ],
        const SizedBox(height: 14),
        _onLeave(
          TextField(
            controller: _deliveryAddress,
            onChanged: (text) => _typed(_saveDeliveryAddress, text),
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Deliver to / contact', hintText: 'Hotel address and a phone number'),
          ),
        ),
        const SizedBox(height: 14),
        _onLeave(
          TextField(
            controller: _notes,
            onChanged: (text) => _typed(_saveNotes, text),
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Notes', hintText: 'What is damaged or missing, what the desk said'),
          ),
        ),
      ],
    );
  }
}

/// An item in the bag, with what it was worth; tapping it opens its details.
class _ItemRow extends StatelessWidget {
  const _ItemRow({super.key, required this.product, required this.onOpen});

  final Product product;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final value = product.value;
    final currency = product.currency;
    final worth = value != null && currency != null && currency.isNotEmpty ? formatMoney(value * product.quantity, currency) : null;
    return Semantics(
      container: true,
      button: true,
      label: '${product.name}, ${worth ?? 'no value yet'}',
      onTap: onOpen,
      excludeSemantics: true,
      child: Pressable(
        onTap: onOpen,
        scale: 0.98,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                _Thumb(product: product),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: product.name),
                        if (product.quantity > 1)
                          TextSpan(
                            text: ' ×${product.quantity}',
                            style: TextStyle(color: c.text3),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(fontSize: 15, height: 1.3),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  worth ?? 'Add value',
                  style: t.mono(size: 13, weight: FontWeight.w600, color: worth != null ? c.text : c.warn),
                ),
                const SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 20, color: c.text3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The item's photo, or a box.
class _Thumb extends ConsumerWidget {
  const _Thumb({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final photoId = product.photoId;
    final icon = Icon(Icons.inventory_2_outlined, size: 18, color: c.text3);
    final Uint8List? photo = photoId == null ? null : ref.watch(itemPhotoProvider(photoId)).value;
    final Widget child = photo != null
        ? Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => icon)
        : icon;
    return Container(
      width: 38,
      height: 38,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(11)),
      child: ExcludeSemantics(
        child: SizedBox.expand(child: Center(child: child)),
      ),
    );
  }
}

/// "Total €649.90" per currency, and a note under it.
class _Totals extends StatelessWidget {
  const _Totals({required this.totals, this.note});

  final List<({String currency, double amount})> totals;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final total in totals) Text('Total ${formatMoney(total.amount, total.currency)}', style: t.mono(size: 15)),
          if (note != null) Text(note!, style: t.small.copyWith(color: c.warn)),
        ],
      ),
    );
  }
}

/// A cost while the bag was missing; tapping it opens it to edit.
class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({super.key, required this.expense, required this.onOpen});

  final Expense expense;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final detail = '${expense.date} · ${expenseLabels[expense.category]}${expense.receiptPhotoId != null ? ' · receipt' : ''}';
    return Pressable(
      onTap: onOpen,
      scale: 0.98,
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(11)),
                child: Icon(
                  expense.receiptPhotoId != null ? Icons.receipt_long_outlined : Icons.shopping_bag_outlined,
                  size: 18,
                  color: c.text3,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(fontSize: 15, height: 1.3),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(color: c.text3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(formatMoney(expense.amount, expense.currency), style: t.mono(size: 13)),
            ],
          ),
        ),
      ),
    );
  }
}
