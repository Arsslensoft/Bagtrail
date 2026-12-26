import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../../utils/trip_time.dart';
import 'travel_docs.dart';
import 'trip_sheet.dart';
import 'zone_picker.dart';

/// How long before departure the trip page asks "Gate or delay changed?":
/// about when airports put the gate up and delays show.
const flightUpdateLead = Duration(hours: 24);

/// Whether the trip page offers the row: from [flightUpdateLead] before
/// the flight leaves, delay and all, until it does.
bool offersFlightUpdate(Trip trip, DateTime now) {
  final departure = effectiveDeparture(trip);
  return departure != null && departure.isAfter(now) && !departure.subtract(flightUpdateLead).isAfter(now);
}

/// `Gate K32 · Terminal 2E · Delayed to 14:10`, or null when nothing was
/// typed in. The new time reads on the departure airport's clock, with its
/// zone when the phone's ([phone]) reads differently.
String? flightUpdateSummary(Trip trip, {String? phone}) {
  final parts = [
    if (trip.gate case final gate? when gate.isNotEmpty) 'Gate $gate',
    if (trip.terminal case final terminal? when terminal.isNotEmpty) 'Terminal $terminal',
    if (trip.estimatedDepartureAt case final at?) 'Delayed to ${formatFlightClock(at, zone: trip.departureZone, phone: phone)}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// FlightAware's page for the flight, to check the gate and delays, or null without a flight number.
Uri? flightAwareUrl(Trip trip) {
  final flight = trip.flightNumber?.replaceAll(' ', '').toUpperCase();
  return flight == null || flight.isEmpty ? null : Uri.parse('https://flightaware.com/live/flight/$flight');
}

/// "Gate or delay changed?" on the trip page close to departure: what the
/// traveller typed in so far, and a tap to change it.
class FlightUpdateRow extends ConsumerWidget {
  const FlightUpdateRow({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LinkCard(
    icon: Icons.departure_board_rounded,
    title: 'Gate or delay changed?',
    status: flightUpdateSummary(trip, phone: ref.watch(phoneZoneProvider)) ?? 'Type in what the airport shows',
    onTap: () => showFlightUpdateSheet(context, trip),
  );
}

Future<Trip?> showFlightUpdateSheet(BuildContext context, Trip trip) => showAppSheet<Trip>(context, (_) => FlightUpdateSheet(trip: trip));

/// The gate, the terminal and the new departure time, as the airport shows
/// them. The widgets and reminders follow what is saved.
class FlightUpdateSheet extends ConsumerStatefulWidget {
  const FlightUpdateSheet({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<FlightUpdateSheet> createState() => _FlightUpdateSheetState();
}

class _FlightUpdateSheetState extends ConsumerState<FlightUpdateSheet> {
  late final _gate = TextEditingController(text: widget.trip.gate ?? '');
  late final _terminal = TextEditingController(text: widget.trip.terminal ?? '');

  /// The zone the new time is typed in: the departure's, as the airport's
  /// screens show it, or the phone's for a trip that keeps none.
  late final String? _zone = zoneNamed(widget.trip.departureZone) == null ? ref.read(phoneZoneProvider) : widget.trip.departureZone;
  late DateTime? _delayed = switch (parseIso(widget.trip.estimatedDepartureAt)) {
    final at? => fieldClock(at, _zone),
    null => null,
  };

  @override
  void dispose() {
    _gate.dispose();
    _terminal.dispose();
    super.dispose();
  }

  void _save() {
    String? orNull(String text) => text.trim().isEmpty ? null : text.trim().toUpperCase();
    final delayed = _delayed;
    final trip = ref
        .read(tripsRepositoryProvider)
        .updateTrip(
          widget.trip.id,
          (trip) => trip.copyWith(
            gate: orNull(_gate.text),
            terminal: orNull(_terminal.text),
            estimatedDepartureAt: delayed == null ? null : isoString(instantAt(delayed, _zone)),
          ),
        );
    unawaited(HapticFeedback.lightImpact());
    Navigator.of(context).pop(trip);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final scheduled = parseIso(widget.trip.departureAt);
    final track = flightAwareUrl(widget.trip);
    return AppSheet(
      title: 'Gate or delay',
      subtitle: widget.trip.flightNumber,
      icon: Icons.departure_board_rounded,
      actions: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop()),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: AppButton(label: 'Save', large: true, expand: true, onPressed: _save),
            ),
          ],
        ),
      ],
      children: [
        Text('Type them in once the airport shows them. Your widget and reminders follow.', style: t.small.copyWith(color: c.text2)),
        const SizedBox(height: 18),
        GateFields(gate: _gate, terminal: _terminal),
        if (scheduled != null) ...[
          const SizedBox(height: 18),
          DateTimeField(
            label: 'Delayed to (optional)',
            value: _delayed,
            fallback: fieldClock(scheduled, _zone),
            onChanged: (time) => setState(() => _delayed = time),
            zone: ZoneButton(label: 'Delayed to', zone: _zone, at: scheduled),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'Scheduled ${formatClock(widget.trip.departureAt!, zone: _zone)}',
              style: t.caption.copyWith(color: c.text3),
            ),
          ),
        ],
        if (track != null) ...[
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: Icon(Icons.open_in_new_rounded, size: 15, color: c.text),
              label: const Text('Check on FlightAware'),
              side: BorderSide(color: c.lineStrong),
              backgroundColor: c.surface,
              onPressed: () async {
                try {
                  await ref.read(externalUrlOpenerProvider)(track);
                } catch (_) {
                  if (context.mounted) showAppSnack(context, "Couldn't open FlightAware");
                }
              },
            ),
          ),
        ],
      ],
    );
  }
}
