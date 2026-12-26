import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/airports.dart';
import '../../utils/trip_time.dart';
import 'delete_trip.dart';
import 'trip_actions.dart';
import 'trip_card.dart';

/// The next departure as a boarding pass: the airport codes flipping in on
/// departure-board tiles, a plane flying the route between them, a tear
/// line, and a live countdown over the bags' colours.
class NextTripCard extends ConsumerWidget {
  const NextTripCard({
    super.key,
    required this.trip,
    required this.bags,
    required this.onDelete,
    required this.onEdit,
    required this.onExport,
  });

  final Trip trip;
  final List<Luggage> bags;
  final void Function(String id) onDelete;
  final void Function(Trip trip) onEdit;
  final void Function(Trip trip) onExport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final hue = hexColor(trip.color);
    final fromCode = (trip.fromAirportCode ?? '').toUpperCase();
    final toCode = (trip.toAirportCode ?? '').toUpperCase();
    final hasRoute = fromCode.isNotEmpty && toCode.isNotEmpty;
    final fromAirport = fromCode.isEmpty ? null : ref.watch(airportInfoProvider(fromCode)).value;
    final toAirport = toCode.isEmpty ? null : ref.watch(airportInfoProvider(toCode)).value;
    final now = ref.watch(clockProvider)();
    final phone = ref.watch(phoneZoneProvider);
    final departure = effectiveDeparture(trip) ?? now;
    final itemCount = bags.fold(0, (sum, bag) => sum + bag.itemCount);
    final incoming = trip.direction == TripDirection.incoming;
    final departs = flightClockText(trip.departureAt, zone: trip.departureZone, phone: phone);
    final lands = flightClockText(trip.arrivalAt, zone: trip.arrivalZone, phone: phone);
    // A line for the zone under both times when either shows one, so that the two ends stay level.
    final zoned = departs?.hint != null || lands?.hint != null;
    final meta = [
      if (trip.flightNumber case final flight? when flight.isNotEmpty) flight,
      if (trip.departureAt case final at?) formatTripDate(at, now: now, zone: trip.departureZone, phone: phone),
    ].join(' · ');

    return Rise(
      index: 3,
      child: SwipeActions(
        label: trip.name,
        layout: SwipeLayout.column,
        radius: 26,
        actions: tripActions(trip, onDelete: onDelete, onEdit: onEdit, onExport: onExport, deleteNote: tripDeleteNote(ref, trip.id)),
        child: AppCard(
          radius: 26,
          elevated: true,
          padding: EdgeInsets.zero,
          // A wash of the trip's colour from the top corner, fading into the
          // card before the tear line. The gradient is the card's whole fill.
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: const Alignment(-0.4, 0.5),
            colors: [c.tintOver(hue, c.isDark ? 0.14 : 0.12), c.surface],
          ),
          onTap: () => context.push(Routes.trip(trip.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'NEXT DEPARTURE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.eyebrow(color: c.text3),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Pill(
                          label: incoming ? 'Incoming' : 'Outgoing',
                          icon: incoming ? Icons.flight_land_rounded : Icons.flight_takeoff_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TripNameHero(trip: trip, style: t.headline),
                  ],
                ),
              ),
              if (hasRoute)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: _Endpoint(
                          code: fromCode,
                          city: fromAirport?.city,
                          time: departs,
                          zoned: zoned,
                          delay: const Duration(milliseconds: 260),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(bottom: 30 + (zoned ? 16 : 0)),
                        child: const RouteArc(width: 96, height: 48),
                      ),
                      Expanded(
                        child: _Endpoint(
                          code: toCode,
                          city: toAirport?.city,
                          time: lands,
                          zoned: zoned,
                          delay: const Duration(milliseconds: 470),
                          end: true,
                        ),
                      ),
                    ],
                  ),
                ),
              const Perforation(),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Departs in', style: t.caption.copyWith(color: c.text3)),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Countdown(target: departure),
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              meta,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.mono(size: 12, weight: FontWeight.w500, color: c.text2),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (bags.isNotEmpty) ...[
                          HueStack(colors: [for (final bag in bags) hexColor(bag.color)]),
                          const SizedBox(height: 8),
                        ],
                        Text('${countOf(bags.length, 'bag')} · ${countOf(itemCount, 'item')}', style: t.caption.copyWith(color: c.text2)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One end of the route: the code on flip tiles, the city under it, and the time.
class _Endpoint extends StatelessWidget {
  const _Endpoint({required this.code, required this.delay, this.city, this.time, this.zoned = false, this.end = false});

  final String code;
  final String? city;
  final FlightClockText? time;
  final Duration delay;

  /// Keeps a line under the time for its zone, which either end shows.
  final bool zoned;

  /// Aligned to the right, for the destination.
  final bool end;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SplitFlap(code: code, delay: delay),
        ),
        const SizedBox(height: 8),
        Text(
          city ?? ' ',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: t.small.copyWith(color: c.text2, height: 1.3),
        ),
        if (time case final time?) ...[
          const SizedBox(height: 2),
          Text(time.clock, style: t.mono(size: 15)),
          // The zone under the time, where the phone's clock reads differently.
          if (zoned) Text(time.hint ?? '', style: t.caption.copyWith(color: c.text3, height: 1.2)),
        ],
      ],
    );
  }
}
