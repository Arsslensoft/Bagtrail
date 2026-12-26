import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/boarding_pass.dart';
import '../../utils/share_file.dart';
import '../../utils/trip_time.dart';
import '../allowance/allowance_card.dart';
import '../allowance/allowance_sheet.dart';
import '../allowance/rules.dart';
import '../claim_pack/claim_pack_card.dart';
import '../customs/advisor.dart';
import '../customs/customs_flow.dart';
import '../found_tag/found_tag_section.dart';
import '../scan/barcode_scanner.dart';
import '../snap_to_add/snap_sheet.dart';
import '../trips/travel_docs.dart';
import '../trips/trip_actions.dart';
import 'item_details_sheet.dart';
import 'luggage_qr_sheet.dart';
import 'luggage_sheet.dart';
import 'product_credit.dart';
import 'product_item.dart';

const _severityRank = {CustomsTagColor.error: 0, CustomsTagColor.warning: 1, CustomsTagColor.info: 2, CustomsTagColor.neutral: 3};

/// The bag tag number as the traveller types it: digits only, at most ten,
/// grouped for reading (`0 220 123456`).
class BagTagFormatter extends TextInputFormatter {
  const BagTagFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10) digits = digits.substring(0, 10);
    final text = formatBaggageTag(digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// The departure day as airlines print it on a tag, `17 OCT`, on the
/// departure airport's clock; null without a date.
String? tagDate(Trip? trip, {String? phone}) {
  final instant = parseIso(trip?.departureAt);
  if (instant == null) return null;
  return DateFormat('d MMM').format(flightClock(instant, zone: trip?.departureZone, phone: phone)).toUpperCase();
}

enum _Tab { items, docs }

/// One bag: what is packed in it, with customs and security hints on each
/// item, its weight against the airline's limit, and on its second tab the
/// bag tag, the boarding pass and the if-found tag.
class LuggageDetailPage extends ConsumerStatefulWidget {
  const LuggageDetailPage({super.key, required this.tripId, required this.luggageId});

  final String tripId;
  final String luggageId;

  @override
  ConsumerState<LuggageDetailPage> createState() => _LuggageDetailPageState();
}

class _LuggageDetailPageState extends ConsumerState<LuggageDetailPage> {
  _Tab _tab = _Tab.items;
  String _filter = 'all';

  /// The bag as last shown, so the page stays drawn while it leaves after a delete.
  Luggage? _last;
  bool _deleting = false;

  TripsRepository get _repository => ref.read(tripsRepositoryProvider);

  void _goToTrip() => context.go(Routes.trip(widget.tripId));

  void _setTab(_Tab tab) => setState(() => _tab = tab);

  void _scan() => context.push(Routes.scan(widget.tripId, widget.luggageId));

  void _snap() => showSnapSheet(context, luggageId: widget.luggageId);

  Future<void> _export(Luggage luggage) async {
    try {
      final json = const JsonEncoder.withIndent('  ').convert(_repository.exportLuggage(luggage.id));
      final fileName = exportFileName(luggage.name, 'bag', now: ref.read(clockProvider)());
      await ref
          .read(fileSharerProvider)
          .saveJsonFile(
            fileName,
            json,
            ShareCopy(title: 'Bag export: ${luggage.name}', text: 'Exported bag data ($fileName)'),
            origin: shareOrigin(context),
          );
    } on NotFoundError {
      // Nothing to export; the bag was removed meanwhile.
    }
  }

  void _delete(Luggage luggage) {
    setState(() => _deleting = true);
    _goToTrip();
    _repository.deleteLuggage(luggage.id);
  }

  List<AppAction> _actions(Luggage luggage) => luggageActions(
    luggage,
    onDelete: (_) => _delete(luggage),
    onEdit: (luggage) => unawaited(showLuggageSheet(context, tripId: widget.tripId, existing: luggage)),
    onExport: (luggage) => unawaited(_export(luggage)),
  );

  @override
  Widget build(BuildContext context) {
    final watched = ref.watch(luggageProvider(widget.luggageId));
    if (watched != null) _last = watched;
    final luggage = _deleting ? _last : watched;
    if (luggage == null) return _NotFound(onBack: _goToTrip);

    final trip = ref.watch(tripProvider(widget.tripId));
    // The same classification the trip page shows: the cloud check or Apple
    // Intelligence when they answer, the keyword rules until then.
    final tags = ref.watch(luggageCustomsTagsProvider(luggage.id));
    final airport = ref.watch(customsDestinationProvider(widget.tripId)).airport;
    List<ProductCustomsTag> tagsFor(Product product) => tags[product.id] ?? const [];

    final hue = hexColor(luggage.color);

    return AppPage(
      onBack: () => context.canPop() ? context.pop() : _goToTrip(),
      glow: hue,
      actions: [ActionButtons(framed: true, semanticLabel: 'Bag options', actions: _actions(luggage))],
      dock: Dock(
        children: [
          Expanded(
            child: AppButton(label: 'Scan items', icon: Icons.qr_code_scanner_rounded, large: true, expand: true, onPressed: _scan),
          ),
          DockIconButton(icon: Icons.photo_camera_rounded, label: 'Snap to add', onPressed: _snap),
          DockIconButton(
            icon: Icons.qr_code_2_rounded,
            label: 'QR Code',
            onPressed: luggage.products.isEmpty ? null : () => showLuggageQRSheet(context, luggageId: luggage.id),
          ),
        ],
      ),
      children: [
        const SizedBox(height: 8),
        Rise(
          index: 1,
          child: _Header(luggage: luggage, trip: trip),
        ),
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: _Stats(luggage: luggage, declare: declareCountFor(luggage, tags)),
        ),
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: AllowanceCard(
            luggageId: luggage.id,
            onOpen: () => showAllowanceSheet(context, luggageId: luggage.id),
          ),
        ),
        const SizedBox(height: 10),
        Rise(index: 2, child: ClaimPackCard(luggageId: luggage.id)),
        const SizedBox(height: 20),
        Rise(
          index: 3,
          child: SegmentedControl<_Tab>(
            semanticLabel: 'Bag sections',
            value: _tab,
            onChanged: _setTab,
            options: const [SegmentOption(_Tab.items, 'Items'), SegmentOption(_Tab.docs, 'Tag & pass')],
          ),
        ),
        SlideSwitcher(
          direction: _tab == _Tab.docs ? 1 : -1,
          child: KeyedSubtree(
            key: ValueKey(_tab),
            child: _tab == _Tab.items
                ? _items(luggage, tagsFor)
                : _Docs(luggage: luggage, trip: trip, destinationName: trip?.toAirportCode != null ? airport?.name : null),
          ),
        ),
      ],
    );
  }

  Widget _items(Luggage luggage, List<ProductCustomsTag> Function(Product) tagsFor) {
    if (luggage.products.isEmpty) {
      return EmptyState(
        scene: Ill.packingEmpty,
        title: 'No products yet',
        body: 'Scan barcodes to add what you pack, or snap a photo of things without one. Adding an item again counts one more.',
        actions: [
          AppButton(label: 'Start scanning', icon: Icons.qr_code_scanner_rounded, large: true, onPressed: _scan),
          AppButton.quiet(label: 'Snap to add', icon: Icons.photo_camera_rounded, large: true, onPressed: _snap),
        ],
      );
    }

    final ruleTags = ruleTagsByProduct(checkBagRules(luggage));
    final counts = <String, ({ProductCustomsTag tag, int count})>{};
    for (final product in luggage.products) {
      for (final tag in tagsFor(product)) {
        counts[tag.id] = (tag: counts[tag.id]?.tag ?? tag, count: (counts[tag.id]?.count ?? 0) + 1);
      }
    }
    final tagFilters = counts.values.sorted(
      (a, b) => _severityRank[a.tag.color]!.compareTo(_severityRank[b.tag.color]!) != 0
          ? _severityRank[a.tag.color]!.compareTo(_severityRank[b.tag.color]!)
          : b.count.compareTo(a.count),
    );
    final chips = [
      (id: 'all', label: 'All', count: luggage.products.length),
      for (final f in tagFilters) (id: f.tag.id, label: f.tag.label, count: f.count),
    ];
    // A filter whose items have all gone shows everything again.
    final filter = chips.any((chip) => chip.id == _filter) ? _filter : 'all';
    final visible = filter == 'all' ? luggage.products : luggage.products.where((p) => tagsFor(p).any((t) => t.id == filter)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chips.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Rise(
              index: 4,
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                label: 'Filter by customs tag',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final chip in chips)
                      ToggleChip(
                        style: ToggleChipStyle.solid,
                        selected: filter == chip.id,
                        label: chip.label,
                        count: chip.count,
                        onTap: () => setState(() => _filter = chip.id),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),
        for (final (i, product) in visible.indexed)
          Padding(
            key: ValueKey(product.id),
            padding: const EdgeInsets.only(bottom: 10),
            child: Rise(
              index: math.min(i, 8),
              delay: const Duration(milliseconds: 60),
              child: ProductItem(
                product: product,
                customsTags: tagsFor(product),
                ruleTags: ruleTags[product.id] ?? const [],
                onDelete: (productId) => removeProductWithUndo(context, ref, luggageId: luggage.id, productId: productId),
                onUpdateQuantity: (productId, quantity) => _repository.updateProductQuantity(luggage.id, productId, quantity),
                onOpen: (productId) => showItemDetailsSheet(context, luggageId: luggage.id, productId: productId),
              ),
            ),
          ),
        if (visible.any(fromProductDatabase)) const ProductCredit(textAlign: TextAlign.center),
      ],
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => AppPage(
    onBack: onBack,
    children: [
      const SizedBox(height: 24),
      const Rise(index: 1, child: Illustration(Ill.noResults, height: 180)),
      const SizedBox(height: 20),
      Rise(
        index: 2,
        child: Notice(message: 'Luggage not found.', tone: NoticeTone.error, actionLabel: 'Go back', onAction: onBack),
      ),
    ],
  );
}

/// The bag in its colour, its name, and what it belongs to.
class _Header extends StatelessWidget {
  const _Header({required this.luggage, required this.trip});

  final Luggage luggage;
  final Trip? trip;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final hue = hexColor(luggage.color);
    final description = luggage.description?.trim();
    final context0 = description != null && description.isNotEmpty ? description : trip?.name;
    final flight = trip?.flightNumber;
    return Row(
      children: [
        Hero(
          tag: 'bag-${luggage.id}',
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: hue.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: hue.withValues(alpha: 0.18)),
            ),
            child: Center(
              child: BagGlyph(color: hue, size: 38, wobble: true, delay: const Duration(milliseconds: 200)),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, container: true, child: Text(luggage.name, style: t.title)),
              if (context0 != null || flight != null) ...[
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      if (context0 != null) TextSpan(text: context0),
                      if (context0 != null && flight != null) const TextSpan(text: ' · '),
                      if (flight != null)
                        TextSpan(
                          text: flight,
                          style: t.mono(size: 14, weight: FontWeight.w500, color: c.text2),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.small.copyWith(color: c.text2),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// How many products and items the bag holds, counting up, and how many to declare.
class _Stats extends StatelessWidget {
  const _Stats({required this.luggage, required this.declare});

  final Luggage luggage;
  final int declare;

  @override
  Widget build(BuildContext context) {
    final products = luggage.products.length;
    final items = luggage.itemCount;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _CountPill(value: products, label: products == 1 ? 'product' : 'products'),
        _CountPill(value: items, label: items == 1 ? 'item' : 'items'),
        if (declare > 0) _CountPill(value: declare, label: 'to declare', danger: true),
      ],
    );
  }
}

/// A [StatPill] whose number counts to its value.
class _CountPill extends StatelessWidget {
  const _CountPill({required this.value, required this.label, this.danger = false});

  final int value;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = danger ? c.danger : c.text;
    return Semantics(
      container: true,
      label: '$value $label',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Motion.medium,
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: danger ? c.tintOver(c.dangerSolid, 0.1) : c.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: danger ? c.dangerSolid.withValues(alpha: 0.22) : c.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (danger) ...[Icon(Icons.warning_amber_rounded, size: 14, color: ink), const SizedBox(width: 5)],
            CountUp(
              value: value,
              duration: const Duration(milliseconds: 700),
              format: (shown) => '${shown.round()} $label',
              style: TextStyle(
                fontFamily: uiFont,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: ink,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tag & pass
// ---------------------------------------------------------------------------

class _Docs extends StatelessWidget {
  const _Docs({required this.luggage, required this.trip, required this.destinationName});

  final Luggage luggage;
  final Trip? trip;
  final String? destinationName;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BagTagSection(luggage: luggage, trip: trip, destinationName: destinationName),
        const SizedBox(height: 24),
        _BoardingPassSection(luggage: luggage),
        const SizedBox(height: 24),
        FoundTagSection(luggageId: luggage.id),
      ],
    ),
  );
}

/// A section's icon and title, with its buttons on the right.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title, this.actions = const []});

  final IconData icon;
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        Icon(icon, size: 18, color: context.c.text3),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(header: true, container: true, child: Text(title, style: context.t.section)),
        ),
        ...actions,
      ],
    ),
  );
}

/// The dashed place for a document not added yet: what it is for, and the ways to add it.
class _Missing extends StatelessWidget {
  const _Missing({super.key, required this.message, required this.actions});

  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DashedBox(
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.t.small.copyWith(color: context.c.text2),
          ),
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    ),
  );
}

class _BagTagSection extends ConsumerStatefulWidget {
  const _BagTagSection({required this.luggage, required this.trip, required this.destinationName});

  final Luggage luggage;
  final Trip? trip;
  final String? destinationName;

  @override
  ConsumerState<_BagTagSection> createState() => _BagTagSectionState();
}

class _BagTagSectionState extends ConsumerState<_BagTagSection> {
  final _draft = TextEditingController();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _draft.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  void _startEditing() {
    final tag = widget.luggage.baggageTag;
    _draft.text = tag == null ? '' : formatBaggageTag(tag);
    setState(() => _editing = true);
  }

  void _save(String? tag) {
    ref.read(tripsRepositoryProvider).updateLuggage(widget.luggage.id, (luggage) => luggage.copyWith(baggageTag: tag));
    setState(() => _editing = false);
  }

  void _saveDraft() {
    final digits = _draft.text.replaceAll(RegExp(r'\D'), '');
    // A partial number is discarded rather than saved.
    _save(digits.length == 10 ? digits : null);
  }

  Future<void> _scan() async {
    final code = await scanBarcode(
      context,
      title: 'Scan baggage tag',
      subtitle: "Aim at the barcode on the airline's bag sticker",
      mode: ScanMode.bagTag,
      validate: (code) => code.value.replaceAll(RegExp(r'\D'), '').length == 10 ? null : "That isn't a bag tag number.",
    );
    if (code == null || !mounted) return;
    _draft.text = formatBaggageTag(code.value.replaceAll(RegExp(r'\D'), ''));
    if (!_editing) setState(() => _editing = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final luggage = widget.luggage;
    final trip = widget.trip;
    final saved = luggage.baggageTag == null ? null : parseBaggageTag(luggage.baggageTag!);
    final draft = _editing ? parseBaggageTag(_draft.text) : null;

    final Widget body;
    if (_editing) {
      body = Column(
        key: const ValueKey('editing'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Semantics(
            label: 'Baggage tag number',
            child: TextField(
              key: const Key('baggage-tag-number'),
              controller: _draft,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: const [BagTagFormatter()],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saveDraft(),
              style: t.mono(size: 18, weight: FontWeight.w500).copyWith(letterSpacing: 1.4),
              decoration: InputDecoration(
                hintText: '0 000 00000 0',
                prefixIcon: Icon(Icons.local_offer_outlined, size: 18, color: c.text3),
                suffixIcon: IconButton(
                  tooltip: 'Scan baggage tag barcode',
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  onPressed: _scan,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AppButton(label: 'Save', expand: true, onPressed: _saveDraft),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton.secondary(label: 'Cancel', expand: true, onPressed: () => setState(() => _editing = false)),
              ),
            ],
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.out,
            child: draft == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TagBreakdown(info: draft),
                  ),
          ),
        ],
      );
    } else if (saved != null) {
      body = Column(
        key: ValueKey('saved-${saved.raw}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LuggageTag(
            info: saved,
            destinationCode: trip?.toAirportCode?.toUpperCase(),
            destinationName: widget.destinationName,
            flightNumber: trip?.flightNumber,
            dateLabel: tagDate(trip, phone: ref.watch(phoneZoneProvider)),
          ),
          const SizedBox(height: 16),
          TagBreakdown(info: saved),
        ],
      );
    } else {
      body = _Missing(
        key: const ValueKey('missing'),
        message: 'Add the number from the sticker the airline puts on this bag, so you can quote it if the bag goes missing.',
        actions: [
          AppButton.secondary(label: 'Assign baggage tag', icon: Icons.add_rounded, onPressed: _startEditing),
          AppButton.quiet(label: 'Scan tag', icon: Icons.qr_code_scanner_rounded, onPressed: _scan),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          icon: Icons.local_offer_outlined,
          title: 'Baggage tag',
          actions: [
            if (!_editing && saved != null) ...[
              CircleButton(icon: Icons.edit_outlined, label: 'Edit baggage tag', flat: true, color: c.text2, onPressed: _startEditing),
              CircleButton(
                icon: Icons.delete_outline_rounded,
                label: 'Remove baggage tag',
                flat: true,
                color: c.text2,
                onPressed: () => _save(null),
              ),
            ],
          ],
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.out,
          switchOutCurve: Motion.exit,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(sizeFactor: animation, alignment: Alignment.topCenter, child: child),
          ),
          child: body,
        ),
      ],
    );
  }
}

class _BoardingPassSection extends ConsumerWidget {
  const _BoardingPassSection({required this.luggage});

  final Luggage luggage;

  Future<void> _scan(BuildContext context, WidgetRef ref) async {
    final code = await scanBarcode(
      context,
      title: 'Scan boarding pass',
      subtitle: 'Paper or phone wallet both work',
      mode: ScanMode.boardingPass,
      validate: (code) => parseBoardingPass(code.value) == null ? "That isn't a boarding pass." : null,
    );
    if (code == null) return;
    ref.read(tripsRepositoryProvider).updateLuggage(luggage.id, (l) => l.copyWith(boardingPass: code.value));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final raw = luggage.boardingPass;
    final pass = raw == null || raw.isEmpty ? null : parseBoardingPass(raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          icon: Icons.confirmation_number_outlined,
          title: 'Boarding pass',
          actions: [
            if (pass != null) ...[
              CircleButton(
                icon: Icons.qr_code_scanner_rounded,
                label: 'Rescan boarding pass',
                flat: true,
                color: c.text2,
                onPressed: () => _scan(context, ref),
              ),
              CircleButton(
                icon: Icons.delete_outline_rounded,
                label: 'Remove boarding pass',
                flat: true,
                color: c.text2,
                onPressed: () => ref.read(tripsRepositoryProvider).updateLuggage(luggage.id, (l) => l.copyWith(boardingPass: null)),
              ),
            ],
          ],
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: pass != null
              ? Padding(
                  key: ValueKey(pass.raw),
                  padding: const EdgeInsets.only(top: 8),
                  child: BoardingPassTicket(bp: pass),
                )
              : _Missing(
                  key: const ValueKey('missing'),
                  message: "Keep the pass for this bag's flight at hand, with seat, PNR and a live flight tracker.",
                  actions: [
                    AppButton.secondary(
                      label: 'Scan boarding pass',
                      icon: Icons.qr_code_scanner_rounded,
                      onPressed: () => _scan(context, ref),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
