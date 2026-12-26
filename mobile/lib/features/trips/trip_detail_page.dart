import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/airports.dart';
import '../../utils/trip_time.dart';
import '../customs/customs_card.dart';
import '../customs/customs_flow.dart';
import '../departure_board/lock_screen_button.dart';
import '../luggage/luggage_card.dart';
import '../luggage/luggage_sheet.dart';
import '../packing/packing_list_card.dart';
import '../return_check/return_check_card.dart';
import '../tag_guard/tag_guard_card.dart';
import 'delete_trip.dart';
import 'flight_update.dart';
import 'reveal.dart';
import 'trip_actions.dart';
import 'trip_card.dart';
import 'trip_files.dart';
import 'trip_sheet.dart';

/// A trip: a header like a departure board, with the route on flip tiles,
/// the plane flying it and the time to departure, over a dot grid lit in
/// the trip's colour; its numbers; its tools (customs, packing, tag guard,
/// the return check); and its bags.
class TripDetailPage extends ConsumerStatefulWidget {
  const TripDetailPage({super.key, required this.tripId, this.openCustoms = false});

  final String tripId;

  /// Opens the customs check once the page is up, from the customs reminder.
  final bool openCustoms;

  @override
  ConsumerState<TripDetailPage> createState() => _TripDetailPageState();
}

class _TripDetailPageState extends ConsumerState<TripDetailPage> {
  final _search = TextEditingController();
  bool _searchOpen = false;

  /// The trip as last shown, so the page doesn't flash "not found" while it
  /// leaves after the trip was deleted.
  Trip? _shown;
  bool _deleting = false;

  String get _tripId => widget.tripId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _back() => context.canPop() ? context.pop() : context.go(Routes.home);

  void _deleteTrip(String id) {
    setState(() => _deleting = true);
    context.go(Routes.home);
    deleteTrip(ref, id);
  }

  void _toggleSearch() => setState(() {
    if (_searchOpen) _search.clear();
    _searchOpen = !_searchOpen;
  });

  void _newBag() => showLuggageSheet(context, tripId: _tripId);

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(tripProvider(_tripId));
    final trip = current ?? (_deleting ? _shown : null);
    if (trip == null) return _notFound();
    _shown = trip;

    final luggages = ref.watch(tripLuggagesProvider(_tripId));
    final tags = ref.watch(tripCustomsTagsProvider(_tripId));
    final declare = {for (final bag in luggages) bag.id: declareCountFor(bag, tags)};
    final totalItems = luggages.fold(0, (sum, bag) => sum + bag.itemCount);
    final declareTotal = ref.watch(tripDeclareCountProvider(_tripId));
    final query = _search.text.trim().toLowerCase();
    final filtered = [
      for (final bag in luggages)
        if (bag.name.toLowerCase().contains(query) || (bag.description?.toLowerCase().contains(query) ?? false)) bag,
    ];
    final scanTarget = ([...luggages]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).firstOrNull;

    return AppPage(
      onBack: _back,
      glow: hexColor(trip.color),
      actions: [
        ActionButtons(
          framed: true,
          semanticLabel: 'Trip options',
          actions: tripActions(
            trip,
            onDelete: _deleteTrip,
            onEdit: (trip) => showTripSheet(context, existing: trip),
            onExport: (trip) => exportTripFile(context, ref, trip),
            deleteNote: tripDeleteNote(ref, trip.id),
          ),
        ),
      ],
      dock: luggages.isEmpty || scanTarget == null
          ? null
          : Dock(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Scan items',
                    icon: Icons.qr_code_scanner_rounded,
                    large: true,
                    expand: true,
                    onPressed: () => context.push(Routes.scan(_tripId, scanTarget.id)),
                  ),
                ),
                DockIconButton(icon: Icons.ios_share_rounded, label: 'Export trip', onPressed: () => exportTripFile(context, ref, trip)),
              ],
            ),
      children: [
        _TripHeader(trip: trip),
        NowBuilder(
          interval: const Duration(minutes: 1),
          builder: (context, now) => offersFlightUpdate(trip, now)
              ? Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Rise(index: 2, child: FlightUpdateRow(trip: trip)),
                )
              : const SizedBox.shrink(),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: LockScreenButton(trip: trip),
        ),
        const SizedBox(height: 16),
        Rise(
          index: 3,
          // The tiles are narrow: their labels grow with the text size only so far.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: Row(
              children: [
                Expanded(
                  child: StatTile(value: luggages.length, label: 'Bags'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(value: totalItems, label: 'Items'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(value: declareTotal, label: 'Declare', danger: declareTotal > 0),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Rise(
          index: 4,
          child: CustomsCard(tripId: _tripId, autoOpen: widget.openCustoms),
        ),
        Rise(
          index: 4,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PackingListCard(tripId: _tripId),
          ),
        ),
        if (luggages.isNotEmpty)
          Rise(
            index: 4,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: TagGuardCard(tripId: _tripId),
            ),
          ),
        Rise(
          index: 4,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ReturnCheckCard(tripId: _tripId),
          ),
        ),
        Rise(
          index: 5,
          child: SectionHeader(
            title: 'Bags',
            padding: const EdgeInsets.fromLTRB(2, 24, 0, 8),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (luggages.length > 1)
                  CircleButton(
                    icon: _searchOpen ? Icons.close_rounded : Icons.search_rounded,
                    label: _searchOpen ? 'Close search' : 'Search bags',
                    flat: true,
                    onPressed: _toggleSearch,
                  ),
                AppButton.quiet(label: 'Add bag', icon: Icons.add_rounded, onPressed: _newBag),
              ],
            ),
          ),
        ),
        Reveal(
          alignment: Alignment.topCenter,
          child: _searchOpen && luggages.length > 1
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SearchField(controller: _search, hint: 'Search bags...', autofocus: true, onChanged: (_) => setState(() {})),
                )
              : const SizedBox(width: double.infinity),
        ),
        AnimatedSwitcher(
          duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
          switchInCurve: Motion.out,
          switchOutCurve: Motion.exit,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: luggages.isEmpty
              ? EmptyState(
                  key: const ValueKey('empty'),
                  compact: true,
                  scene: Ill.bagsEmpty,
                  title: 'No bags yet',
                  body: 'Add each suitcase, backpack or tote, then scan what goes in it.',
                  actions: [AppButton(label: 'Add your first bag', icon: Icons.add_rounded, large: true, onPressed: _newBag)],
                )
              : filtered.isEmpty
              ? Padding(
                  key: const ValueKey('no-match'),
                  padding: const EdgeInsets.only(top: 4),
                  child: Notice(message: 'No bags match your search.', icon: Icons.search_off_rounded),
                )
              : _BagGrid(
                  key: const ValueKey('bags'),
                  bags: filtered,
                  declare: declare,
                  showAdd: query.isEmpty,
                  onAdd: _newBag,
                  onDelete: (id) => ref.read(tripsRepositoryProvider).deleteLuggage(id),
                  onEdit: (bag) => showLuggageSheet(context, tripId: _tripId, existing: bag),
                  onExport: (bag) => exportLuggageFile(context, ref, bag),
                ),
        ),
      ],
    );
  }

  Widget _notFound() => AppPage(
    children: [
      const SizedBox(height: 12),
      const Illustration(Ill.noResults, height: 180),
      const SizedBox(height: 18),
      Notice(tone: NoticeTone.error, message: 'Trip not found.', actionLabel: 'Go back', onAction: () => context.go(Routes.home)),
    ],
  );
}

/// The top of the trip's page, as a departure board.
class _TripHeader extends ConsumerWidget {
  const _TripHeader({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final fromCode = (trip.fromAirportCode ?? '').toUpperCase();
    final toCode = (trip.toAirportCode ?? '').toUpperCase();
    final fromAirport = fromCode.isEmpty ? null : ref.watch(airportInfoProvider(fromCode)).value;
    final toAirport = toCode.isEmpty ? null : ref.watch(airportInfoProvider(toCode)).value;
    final incoming = trip.direction == TripDirection.incoming;
    final hue = hexColor(trip.color);
    final phone = ref.watch(phoneZoneProvider);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(left: -20, right: -20, top: -24, bottom: -40, child: DotGrid()),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Rise(
              index: 1,
              child: NowBuilder(
                interval: const Duration(minutes: 1),
                builder: (context, now) => Row(
                  children: [
                    TripBadge(trip: trip, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        [
                          incoming ? 'Incoming' : 'Outgoing',
                          if (trip.departureAt case final at?) formatTripDate(at, now: now, zone: trip.departureZone, phone: phone),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.small.copyWith(color: c.text2),
                      ),
                    ),
                    if (trip.flightNumber case final flight? when flight.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(
                        flight,
                        style: t.mono(size: 13, weight: FontWeight.w500, color: c.text3).copyWith(letterSpacing: 1),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Rise(
              index: 1,
              child: Semantics(
                header: true,
                child: TripNameHero(trip: trip, maxLines: 3, style: t.display.copyWith(fontSize: 34, letterSpacing: -1.02, height: 1.08)),
              ),
            ),
            if (trip.description case final description? when description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Rise(
                index: 1,
                child: Text(description, style: t.body.copyWith(color: c.text2)),
              ),
            ],
            if (fromCode.isNotEmpty && toCode.isNotEmpty) ...[
              const SizedBox(height: 24),
              Rise(
                index: 2,
                child: _Route(trip: trip, fromCode: fromCode, toCode: toCode, from: fromAirport, to: toAirport, hue: hue, phone: phone),
              ),
            ],
            _DepartsIn(trip: trip),
          ],
        ),
      ],
    );
  }
}

/// The route across the header: each code on large flip tiles, its city and
/// time, and the plane drawing the arc between them once, with how long the
/// flight is under it.
class _Route extends StatelessWidget {
  const _Route({
    required this.trip,
    required this.fromCode,
    required this.toCode,
    required this.from,
    required this.to,
    required this.hue,
    required this.phone,
  });

  final Trip trip;
  final String fromCode;
  final String toCode;
  final AirportInfo? from;
  final AirportInfo? to;
  final Color hue;

  /// The phone's time zone, which each time is told against.
  final String? phone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final duration = formatDuration(trip.departureAt, trip.arrivalAt);
    final departure = flightClockText(trip.departureAt, zone: trip.departureZone, phone: phone);
    final arrival = flightClockText(trip.arrivalAt, zone: trip.arrivalZone, phone: phone);
    // A line for the zone under both times when either shows one, so that the two ends stay level.
    final zoned = departure?.hint != null || arrival?.hint != null;

    Widget end(String code, AirportInfo? airport, FlightClockText? at, Duration delay, {bool right = false}) {
      final place = (airport?.city.isNotEmpty ?? false) ? airport!.city : (airport?.name ?? ' ');
      return Column(
        crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: SplitFlap(code: code, size: FlapSize.lg, delay: delay),
          ),
          const SizedBox(height: 10),
          Tooltip(
            message: airport?.name ?? '',
            child: Text(
              place,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: right ? TextAlign.end : TextAlign.start,
              style: t.small.copyWith(color: c.text2, height: 1.3),
            ),
          ),
          if (at != null) ...[
            const SizedBox(height: 2),
            Text(at.clock, style: t.mono(size: 18)),
            // The zone under the time, where the phone's clock reads differently.
            if (zoned) Text(at.hint ?? '', style: t.caption.copyWith(color: c.text3, height: 1.3)),
          ],
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: end(fromCode, from, departure, const Duration(milliseconds: 200))),
        Padding(
          padding: EdgeInsets.only(bottom: (departure != null || arrival != null ? 34 : 14) + (zoned ? 17 : 0)),
          child: SizedBox(
            width: 112,
            height: 70,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned(left: 0, right: 0, top: 0, child: RouteArc(width: 112, height: 52, mode: RouteArcMode.once)),
                if (duration != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 54,
                    child: Text(
                      duration,
                      textAlign: TextAlign.center,
                      style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: end(toCode, to, arrival, const Duration(milliseconds: 410), right: true)),
      ],
    );
  }
}

/// "Departs in 2d 13h", in the accent, while the trip is still to come,
/// with the gate once it is known.
class _DepartsIn extends ConsumerWidget {
  const _DepartsIn({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final departure = effectiveDeparture(trip);
    if (departure == null) return const SizedBox.shrink();
    final gate = [
      if (trip.terminal case final terminal? when terminal.isNotEmpty) 'T$terminal',
      if (trip.gate case final gate? when gate.isNotEmpty) 'Gate $gate',
    ].join(' · ');
    return NowBuilder(
      interval: const Duration(seconds: 30),
      builder: (context, now) {
        if (!departure.isAfter(now)) return const SizedBox.shrink();
        final c = context.c;
        final t = context.t;
        Widget pill(List<Widget> children) => Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(15)),
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        );
        return Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Rise(
            index: 2,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pill([
                  Text(
                    trip.estimatedDepartureAt == null ? 'Departs in ' : 'Delayed, departs in ',
                    style: t.smallStrong.copyWith(fontSize: 13, color: c.accentText),
                  ),
                  Text(formatTimeUntil(departure.difference(now)), style: t.mono(size: 13, color: c.accentText)),
                ]),
                if (gate.isNotEmpty) pill([Text(gate, style: t.mono(size: 13, color: c.accentText))]),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The bags two by two, with a dashed "New bag" tile at the end, each row
/// as tall as its taller tile.
class _BagGrid extends StatelessWidget {
  const _BagGrid({
    super.key,
    required this.bags,
    required this.declare,
    required this.showAdd,
    required this.onAdd,
    required this.onDelete,
    required this.onEdit,
    required this.onExport,
  });

  final List<Luggage> bags;
  final Map<String, int> declare;
  final bool showAdd;
  final VoidCallback onAdd;
  final void Function(String id) onDelete;
  final void Function(Luggage luggage) onEdit;
  final void Function(Luggage luggage) onExport;

  /// Two tiles side by side, as tall as the taller one.
  Widget _pair(Widget first, Widget? second) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: first),
        const SizedBox(width: 12),
        Expanded(child: second ?? const SizedBox()),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      for (final (i, bag) in bags.indexed)
        LuggageCard(
          key: ValueKey(bag.id),
          luggage: bag,
          index: i,
          declareCount: declare[bag.id] ?? 0,
          onDelete: onDelete,
          onEdit: onEdit,
          onExport: onExport,
        ),
      if (showAdd)
        Rise(
          index: bags.length,
          delay: const Duration(milliseconds: 380),
          child: AddTile(label: 'New bag', onTap: onAdd),
        ),
    ];
    return Column(
      children: [
        for (var row = 0; row < tiles.length; row += 2)
          Padding(
            padding: EdgeInsets.only(bottom: row + 2 < tiles.length ? 12 : 0),
            child: _pair(tiles[row], row + 1 < tiles.length ? tiles[row + 1] : null),
          ),
      ],
    );
  }
}
