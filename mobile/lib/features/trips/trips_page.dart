import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/trip_time.dart';
import 'delete_trip.dart';
import 'next_trip_card.dart';
import 'reveal.dart';
import 'trip_card.dart';
import 'trip_files.dart';
import 'trip_sheet.dart';

enum _Tab { upcoming, past }

/// Dated trips first, soonest first; undated ones after, the most recently changed first.
int _byDepartureAsc(Trip a, Trip b) {
  final ta = departureTime(a);
  final tb = departureTime(b);
  if (ta != null && tb != null) return ta.compareTo(tb);
  if (ta != null) return -1;
  if (tb != null) return 1;
  return b.updatedAt.compareTo(a.updatedAt);
}

List<Trip> _sorted(Iterable<Trip> trips, Comparator<Trip> compare) {
  final list = [...trips];
  // Stable, as JavaScript's sort is, so trips that tie keep their order.
  mergeSort(list, compare: compare);
  return list;
}

/// The home screen: the next departure as a boarding pass with a live
/// countdown, the trips after it, and past trips on their own tab. Trips
/// can be searched, imported from a file, and made from a boarding pass.
class TripsPage extends ConsumerStatefulWidget {
  const TripsPage({super.key});

  @override
  ConsumerState<TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends ConsumerState<TripsPage> {
  final _search = TextEditingController();
  bool _searchOpen = false;
  _Tab _tab = _Tab.upcoming;
  bool _transferring = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggleSearch() => setState(() {
    if (_searchOpen) _search.clear();
    _searchOpen = !_searchOpen;
  });

  Future<void> _create({bool withScanner = false}) => showTripSheet(context, startWithScanner: withScanner);

  void _edit(Trip trip) => showTripSheet(context, existing: trip);

  void _delete(String id) => deleteTrip(ref, id);

  Future<void> _export(Trip trip) async {
    setState(() => _transferring = true);
    await exportTripFile(context, ref, trip);
    if (mounted) setState(() => _transferring = false);
  }

  Future<void> _import() async {
    if (_transferring) return;
    setState(() => _transferring = true);
    await importTripFile(context, ref);
    if (mounted) setState(() => _transferring = false);
  }

  @override
  Widget build(BuildContext context) => NowBuilder(interval: const Duration(minutes: 1), builder: _build);

  Widget _build(BuildContext context, DateTime now) {
    final c = context.c;
    final t = context.t;
    final trips = ref.watch(tripsProvider);
    final luggages = ref.watch(luggagesProvider);
    final bagsByTrip = groupBy<Luggage, String>(luggages, (bag) => bag.tripId);
    List<Luggage> bagsFor(String tripId) => bagsByTrip[tripId] ?? const [];

    final upcoming = _sorted(trips.where((trip) => !isTripPast(trip, now)), _byDepartureAsc);
    final past = _sorted(trips.where((trip) => isTripPast(trip, now)), (a, b) => _byDepartureAsc(b, a));
    final nextTrip = upcoming.firstWhereOrNull((trip) => effectiveDeparture(trip)?.isAfter(now) ?? false);
    final later = [
      for (final trip in upcoming)
        if (trip != nextTrip) trip,
    ];
    final totalItems = luggages.fold(0, (sum, bag) => sum + bag.itemCount);

    final query = _search.text.trim().toLowerCase();
    final searchOpen = _searchOpen && trips.isNotEmpty;
    final searching = searchOpen && query.isNotEmpty;
    final filtered = [
      for (final trip in trips)
        if (trip.name.toLowerCase().contains(query) || (trip.description?.toLowerCase().contains(query) ?? false)) trip,
    ];

    Widget row(Trip trip, int index, {bool isPast = false}) => Padding(
      key: ValueKey(trip.id),
      padding: const EdgeInsets.only(bottom: 10),
      child: TripCard(
        trip: trip,
        index: index,
        past: isPast,
        bagCount: bagsFor(trip.id).length,
        onDelete: _delete,
        onEdit: _edit,
        onExport: _export,
      ),
    );

    final Widget body;
    if (trips.isEmpty) {
      body = EmptyState(
        key: const ValueKey('empty'),
        scene: Ill.tripsEmpty,
        title: 'No trips yet',
        body: 'Create a trip, or scan a boarding pass to fill one in for you.',
        actions: [
          AppButton(label: 'Create trip', icon: Icons.add_rounded, large: true, onPressed: _create),
          AppButton.quiet(label: 'Import a trip file', icon: Icons.upload_file_outlined, onPressed: _transferring ? null : _import),
        ],
      );
    } else if (searching) {
      body = filtered.isEmpty
          ? const EmptyState(
              key: ValueKey('no-match'),
              compact: true,
              scene: Ill.noResults,
              title: 'No trips match your search.',
              body: 'Search looks in the names and descriptions of your trips.',
            )
          : Column(
              key: const ValueKey('results'),
              children: [for (final (i, trip) in filtered.indexed) row(trip, i, isPast: isTripPast(trip, now))],
            );
    } else {
      body = Column(
        key: const ValueKey('tabs'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Rise(
            index: 2,
            child: SegmentedControl<_Tab>(
              semanticLabel: 'Show trips',
              value: _tab,
              onChanged: (tab) => setState(() => _tab = tab),
              options: const [SegmentOption(_Tab.upcoming, 'Upcoming'), SegmentOption(_Tab.past, 'Past')],
            ),
          ),
          const SizedBox(height: 20),
          SlideSwitcher(
            direction: _tab == _Tab.upcoming ? -1 : 1,
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: _tab == _Tab.upcoming
                  ? _upcoming(nextTrip: nextTrip, later: later, bagsFor: bagsFor, row: row)
                  : _past(past: past, row: row),
            ),
          ),
        ],
      );
    }

    return AppPage(
      title: 'Trips',
      eyebrow: Text(DateFormat.MMMMEEEEd().format(now.toLocal()).toUpperCase(), style: t.eyebrow(color: c.text3)),
      subtitle: trips.isEmpty
          ? null
          : Text('${upcoming.length} upcoming · ${countOf(luggages.length, 'bag')} · ${countOf(totalItems, 'item')}'),
      glow: nextTrip == null ? c.accent : hexColor(nextTrip.color),
      actions: [
        if (trips.isNotEmpty) ...[
          CircleButton(
            icon: _searchOpen ? Icons.close_rounded : Icons.search_rounded,
            label: _searchOpen ? 'Close search' : 'Search trips',
            onPressed: _toggleSearch,
          ),
          CircleButton(icon: Icons.upload_file_outlined, label: 'Import trip file', onPressed: _transferring ? null : _import),
        ],
        CircleButton(icon: Icons.settings_outlined, label: 'Settings', onPressed: () => context.push(Routes.settings)),
      ],
      dock: trips.isEmpty
          ? null
          : Dock(
              children: [
                Expanded(
                  child: AppButton(label: 'New trip', icon: Icons.add_rounded, large: true, expand: true, onPressed: _create),
                ),
                DockIconButton(
                  icon: Icons.confirmation_number_outlined,
                  label: 'New trip from a boarding pass',
                  onPressed: () => _create(withScanner: true),
                ),
              ],
            ),
      children: [
        Reveal(
          alignment: Alignment.topCenter,
          child: searchOpen
              ? Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: SearchField(controller: _search, hint: 'Search trips...', autofocus: true, onChanged: (_) => setState(() {})),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 20),
        AnimatedSwitcher(
          duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
          switchInCurve: Motion.out,
          switchOutCurve: Motion.exit,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: body,
        ),
      ],
    );
  }

  Widget _upcoming({
    required Trip? nextTrip,
    required List<Trip> later,
    required List<Luggage> Function(String tripId) bagsFor,
    required Widget Function(Trip trip, int index, {bool isPast}) row,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nextTrip != null) NextTripCard(trip: nextTrip, bags: bagsFor(nextTrip.id), onDelete: _delete, onEdit: _edit, onExport: _export),
        if (later.isNotEmpty) ...[
          if (nextTrip != null)
            Rise(
              index: 4,
              child: SectionHeader(
                title: 'Later',
                trailing: Text(countOf(later.length, 'trip')),
                padding: const EdgeInsets.fromLTRB(2, 30, 2, 12),
              ),
            ),
          for (final (i, trip) in later.indexed) row(trip, i + 1),
        ],
        if (nextTrip == null && later.isEmpty)
          EmptyState(
            scene: Ill.boardingPass,
            title: 'Nothing planned',
            body: 'Your next trip will show up here with a countdown to departure.',
            actions: [AppButton(label: 'Plan a trip', icon: Icons.add_rounded, onPressed: _create)],
          ),
      ],
    );
  }

  Widget _past({required List<Trip> past, required Widget Function(Trip trip, int index, {bool isPast}) row}) {
    if (past.isEmpty) {
      return const EmptyState(compact: true, scene: Ill.arrival, title: 'No past trips', body: 'Trips move here once you have landed.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final (i, trip) in past.indexed) row(trip, i, isPast: true)],
    );
  }
}
