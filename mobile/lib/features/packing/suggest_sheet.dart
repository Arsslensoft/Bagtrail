import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time_zones.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../../utils/airports.dart';
import '../../utils/climate.dart';
import '../../utils/item_match.dart';
import '../../utils/trip_time.dart';
import 'item_sheet.dart';
import 'suggest.dart';
import 'types.dart';

/// The most nights a list is written for.
const maxNights = 90;

/// Opens [SuggestSheet]. Resolves to the suggestions the traveller kept, or
/// null when the sheet was closed without adding any.
Future<List<NewPackingItem>?> showSuggestSheet(
  BuildContext context, {
  required Trip trip,
  required int defaultNights,
  required List<String> listed,
}) => showAppSheet<List<NewPackingItem>>(context, (_) => SuggestSheet(trip: trip, defaultNights: defaultNights, listed: listed));

/// A packing list from the destination, the dates, the usual weather there
/// and the traveller's plans, written on the phone (`suggest.dart`). Each
/// opening starts from the trip's own length.
class SuggestSheet extends ConsumerStatefulWidget {
  const SuggestSheet({super.key, required this.trip, required this.defaultNights, required this.listed});

  final Trip trip;

  /// Nights to start from, e.g. up to the return trip.
  final int defaultNights;

  /// Names already on the list; those suggestions start unticked.
  final List<String> listed;

  @override
  ConsumerState<SuggestSheet> createState() => _SuggestSheetState();
}

class _SuggestSheetState extends ConsumerState<SuggestSheet> {
  late int _nights = widget.defaultNights.clamp(1, maxNights);
  final List<Plan> _plans = [];
  bool _children = false;
  bool _cabinOnly = false;

  ({PackingSuggestion list, String? weather})? _result;
  Set<int> _selected = {};

  late final Set<String> _listedKeys = {for (final name in widget.listed) nameKey(name)};

  bool _onList(NewPackingItem item) => _listedKeys.contains(nameKey(item.name));

  String get _toCode => (widget.trip.toAirportCode ?? '').toUpperCase();
  String get _fromCode => (widget.trip.fromAirportCode ?? '').toUpperCase();

  /// The day the trip starts, on the departure airport's clock.
  String? get _startDate => flightDate(widget.trip.departureAt, zone: widget.trip.departureZone, phone: ref.read(phoneZoneProvider));

  /// Writes the list. The place and its weather come from tables shipped
  /// with the app: a trip without them still gets a list, for mild weather.
  void _run(AirportInfo? to, AirportInfo? from) {
    final months = monthsOfStay(_startDate, _nights);
    final weather = ref.read(climateTableProvider).value?.at(_toCode, months);
    final list = suggestPackingList(
      SuggestInput(
        country: to?.countryCode,
        originCountry: from?.countryCode,
        weather: weather,
        nights: _nights,
        plans: [..._plans],
        children: _children,
        cabinOnly: _cabinOnly,
      ),
    );
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _result = (list: list, weather: weather == null ? null : weatherLine(weather, place: _place(to), months: months));
      // Everything starts ticked except what is already on the list.
      _selected = {
        for (final (i, item) in list.items.indexed)
          if (!_onList(item)) i,
      };
    });
  }

  String _place(AirportInfo? to) => to == null || to.city.isEmpty ? _toCode : to.city;

  void _reset() => setState(() => _result = null);

  void _add() {
    final result = _result;
    if (result == null || _selected.isEmpty) return;
    Navigator.pop(context, [
      for (final (i, item) in result.list.items.indexed)
        if (_selected.contains(i)) item,
    ]);
  }

  void _toggle(int index) => setState(() {
    if (!_selected.remove(index)) _selected.add(index);
  });

  void _togglePlan(Plan plan) => setState(() {
    if (!_plans.remove(plan)) _plans.add(plan);
  });

  @override
  Widget build(BuildContext context) {
    final toCode = _toCode;
    final fromCode = _fromCode;
    final toLookup = toCode.isEmpty ? null : ref.watch(airportInfoProvider(toCode));
    final from = fromCode.isEmpty ? null : ref.watch(airportInfoProvider(fromCode)).value;
    // Read from the app's own files, so ready a moment after the sheet opens.
    final ready = !(toLookup?.isLoading ?? false) && !ref.watch(climateTableProvider).isLoading;
    final to = toLookup?.value;
    final place = to != null ? [to.city, to.country].where((part) => part.isNotEmpty).join(', ') : toCode;
    final result = _result;
    final count = _selected.length;

    return AppSheet(
      title: 'Suggest a packing list',
      subtitle: place.isEmpty ? null : place,
      icon: Icons.auto_awesome_rounded,
      actions: result == null
          ? [
              AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.pop(context)),
              AppButton(label: 'Suggest a list', large: true, expand: true, onPressed: ready ? () => _run(to, from) : null),
            ]
          : [
              AppButton.secondary(label: 'Back', large: true, expand: true, onPressed: _reset),
              AppButton(label: 'Add $count item${count == 1 ? '' : 's'}', large: true, expand: true, onPressed: count == 0 ? null : _add),
            ],
      children: [
        SlideSwitcher(
          direction: result == null ? -1 : 1,
          child: KeyedSubtree(
            key: ValueKey(result == null ? 'form' : 'result'),
            child: result == null
                ? _form(context, to: to)
                : _Result(result: result.list, weather: result.weather, selected: _selected, onList: _onList, onToggle: _toggle),
          ),
        ),
      ],
    );
  }

  Widget _form(BuildContext context, {required AirportInfo? to}) {
    final c = context.c;
    final t = context.t;
    final departure = widget.trip.departureAt;
    final from = departure == null ? null : formatTripDate(departure, zone: widget.trip.departureZone, phone: ref.watch(phoneZoneProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_toCode.isEmpty) ...[
          const Notice(message: 'Add the destination airport to the trip for a list that fits the place and its weather.'),
          const SizedBox(height: 14),
        ],
        Text(
          _startDate != null && from != null
              ? 'From $from, for the usual weather there at that time of year.'
              : 'Add a departure date to the trip to plan for the weather.',
          style: t.small.copyWith(color: c.text2),
        ),
        const SizedBox(height: 18),
        CountStepper(
          label: 'Nights away',
          value: _nights,
          max: maxNights,
          strong: true,
          fewerLabel: 'Fewer nights',
          moreLabel: 'More nights',
          onChanged: (value) => setState(() => _nights = value),
        ),
        const SizedBox(height: 20),
        Text('Plans', style: t.bodyStrong),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Plans',
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final plan in plans) ToggleChip(selected: _plans.contains(plan), label: plan.label, onTap: () => _togglePlan(plan)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ToggleChip(
              selected: _children,
              label: 'Children coming',
              icon: Icons.child_care_rounded,
              onTap: () => setState(() => _children = !_children),
            ),
            ToggleChip(
              selected: _cabinOnly,
              label: 'Cabin bag only',
              icon: Icons.work_outline_rounded,
              onTap: () => setState(() => _cabinOnly = !_cabinOnly),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.lock_outline_rounded, size: 15, color: c.text3),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Written on this phone from the choices above. Nothing is sent anywhere.',
                style: t.caption.copyWith(color: c.text3),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The list: the weather it plans for, its tips, and the items by section,
/// each ticked to be added.
class _Result extends StatelessWidget {
  const _Result({required this.result, required this.weather, required this.selected, required this.onList, required this.onToggle});

  final PackingSuggestion result;

  /// The usual weather there, in a sentence; null when it isn't known.
  final String? weather;
  final Set<int> selected;
  final bool Function(NewPackingItem item) onList;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final weather = this.weather;
    var row = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Rise(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.tintOver(c.warnSolid, c.isDark ? 0.08 : 0.1),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.warnSolid.withValues(alpha: 0.22)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.wb_sunny_outlined, size: 22, color: c.warn),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        // The unit stays with its number when the line wraps.
                        weather?.replaceAll(' °C', '\u00a0°C') ?? 'No usual weather for this trip, so the list plans for mild weather.',
                        style: t.small.copyWith(color: c.textBody),
                      ),
                      if (weather != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Averages of 2001 to 2025 from NASA POWER, not a forecast. Check one before you leave.',
                          style: t.caption.copyWith(color: c.text3, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (result.summary.isNotEmpty) ...[
          const SizedBox(height: 14),
          Rise(index: 1, child: Text(result.summary, style: t.body.copyWith(fontSize: 15))),
        ],
        if (result.tips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Rise(
            index: 2,
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: 'Tips',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tip in result.tips)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(Icons.lightbulb_outline_rounded, size: 16, color: c.accentText),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(tip, style: t.small.copyWith(color: c.text2)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        for (final category in packingCategories)
          if (result.items.indexed.where((entry) => entry.$2.category == category).toList() case final entries when entries.isNotEmpty)
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: category.label,
              child: Padding(
                padding: const EdgeInsets.only(top: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(header: true, child: Text(category.label.toUpperCase(), style: t.eyebrow())),
                    const SizedBox(height: 4),
                    for (final (i, item) in entries)
                      Rise(
                        index: 3 + (row++).clamp(0, 12),
                        child: _SuggestionRow(
                          item: item,
                          selected: selected.contains(i),
                          onList: onList(item),
                          onToggle: () => onToggle(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({required this.item, required this.selected, required this.onList, required this.onToggle});

  final NewPackingItem item;
  final bool selected;
  final bool onList;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final reason = item.reason;
    final detail = onList ? 'On your list' : reason;
    final quantity = item.quantity > 1 ? ' ×${item.quantity}' : '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onList ? null : onToggle,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            AnimatedCheckbox(
              value: selected,
              semanticLabel: [item.name + quantity, ?detail].where((part) => part.isNotEmpty).join(', '),
              onChanged: onList ? null : (_) => onToggle(),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: item.name),
                            if (quantity.isNotEmpty)
                              TextSpan(
                                text: quantity,
                                style: TextStyle(color: c.text3),
                              ),
                          ],
                        ),
                        style: t.body.copyWith(fontSize: 15, height: 1.3, color: onList ? c.text3 : c.text),
                      ),
                      if (detail != null && detail.isNotEmpty) Text(detail, style: t.caption.copyWith(color: c.text3)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
