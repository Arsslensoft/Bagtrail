/// The departure board: the next flight as the widgets and the lock screen
/// show it, taken from the trips alone. No flight data API: the gate,
/// terminal and delays are what the traveller typed in.
library;

import 'package:collection/collection.dart';

import '../../core/json.dart';
import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/airports.dart';
import '../../utils/boarding_pass.dart';
import '../../utils/trip_time.dart';
import '../tag_guard/reminders.dart';

/// Where the flight stands. The widgets work it out again from the times,
/// with the same leads, as their timelines move on without the app.
enum BoardState {
  /// More than [todayLead] away.
  upcoming,

  /// Within [todayLead] of departure.
  today,

  /// Within [boardingLead] of departure: time to be at the airport.
  boarding,

  /// Departed, not yet arrived.
  inFlight,

  /// Arrived less than [landedHold] ago.
  landed,
}

/// From when the board says "today".
const todayLead = Duration(hours: 24);

/// From when the board says "boarding": when tag guard's desk reminder fires.
const boardingLead = deskLead;

/// How long a landed flight stays on the board.
const landedHold = Duration(hours: 2);

/// How many flights after the board's own it holds, for the widgets to move
/// on to while the app is closed.
const boardNextFlights = 3;

/// The scheme the widgets open the app with, as `bagtrail://trip/<id>?homeWidget`.
/// The `homeWidget` query is how the home_widget plugin tells its taps apart.
const boardScheme = 'bagtrail';

/// The link a widget opens: the trip's page, or the trips list for a private board.
Uri boardUrl(String? tripId) =>
    Uri(scheme: boardScheme, host: tripId == null ? 'trips' : 'trip', path: tripId == null ? null : '/$tripId', query: 'homeWidget');

/// Where a widget's link leads in the app, or null when it isn't one of ours.
String? boardRoute(Uri? url) {
  if (url == null || url.scheme != boardScheme) return null;
  if (url.host == 'trips') return '/';
  final id = url.pathSegments.firstOrNull;
  return url.host == 'trip' && id != null && id.isNotEmpty ? '/trips/${Uri.encodeComponent(id)}' : null;
}

/// What the widgets show: one flight, at the moment it was taken, and the
/// flights after it.
class BoardSnapshot {
  const BoardSnapshot({
    required this.state,
    required this.private,
    required this.departure,
    this.scheduledDeparture,
    this.arrival,
    this.tripId,
    this.name,
    this.flight,
    this.from,
    this.to,
    this.fromCity,
    this.toCity,
    this.gate,
    this.terminal,
    this.seat,
    this.bags = 0,
    this.bagsPacked = 0,
    this.departureZone,
    this.arrivalZone,
    this.next = const [],
  });

  final BoardState state;

  /// Taken while the app lock is on: a countdown only, with nothing that
  /// names the trip, since the widgets' storage isn't encrypted and the lock
  /// screen is public.
  final bool private;

  /// When the flight leaves, delay and all.
  final DateTime departure;

  /// The scheduled time, when a delay moved [departure].
  final DateTime? scheduledDeparture;
  final DateTime? arrival;
  final String? tripId;
  final String? name;
  final String? flight;
  final String? from;
  final String? to;
  final String? fromCity;
  final String? toCity;
  final String? gate;
  final String? terminal;
  final String? seat;
  final int bags;

  /// Bags with something packed in them.
  final int bagsPacked;

  /// The IANA zones the trip keeps for the departure, delay and all, and
  /// the arrival, which the widgets tell their times in, as the app does.
  /// Null for a trip that keeps none, whose times the widgets tell on the
  /// phone's clock, as they always did, and on a private board, whose
  /// countdown says nothing of where the flight goes.
  final String? departureZone;
  final String? arrivalZone;

  /// The other flights on the board or ahead, in the order they depart, up
  /// to [boardNextFlights]: the widgets' timelines pick among them and this
  /// one as [boardSnapshot] would, so the board moves on to the next flight
  /// once this one has left it, though the app is closed. Each is a snapshot
  /// of its own, without flights after it.
  final List<BoardSnapshot> next;

  /// For the widgets: times in milliseconds since the epoch, which Swift and
  /// Kotlin read without a date parser. Unset fields are left out, and so is
  /// [next] when empty; widgets from before [next] and the zones were added
  /// skip them, and tell the times on the phone's clock.
  JsonMap toJson() => compactJson({
    'v': 1,
    'state': state.name,
    'private': private,
    'departure': departure.millisecondsSinceEpoch,
    'scheduledDeparture': scheduledDeparture?.millisecondsSinceEpoch,
    'arrival': arrival?.millisecondsSinceEpoch,
    'url': boardUrl(tripId).toString(),
    'tripId': tripId,
    'name': name,
    'flight': flight,
    'from': from,
    'to': to,
    'fromCity': fromCity,
    'toCity': toCity,
    'gate': gate,
    'terminal': terminal,
    'seat': seat,
    'bags': private ? null : bags,
    'bagsPacked': private ? null : bagsPacked,
    'departureZone': departureZone,
    'arrivalZone': arrivalZone,
    'next': next.isEmpty ? null : [for (final flight in next) flight.toJson()],
  });
}

/// Where [trip] stands at [now], or null when it isn't on the board: no
/// departure, or landed more than [landedHold] ago. A trip without an
/// arrival leaves the board when it departs.
BoardState? boardState(Trip trip, DateTime now) {
  final departure = effectiveDeparture(trip);
  if (departure == null) return null;
  final arrival = parseIso(trip.arrivalAt);
  if (departure.isAfter(now)) {
    final left = departure.difference(now);
    if (left <= boardingLead) return BoardState.boarding;
    if (left <= todayLead) return BoardState.today;
    return BoardState.upcoming;
  }
  if (arrival == null || !arrival.isAfter(departure)) return null;
  if (arrival.isAfter(now)) return BoardState.inFlight;
  return now.difference(arrival) < landedHold ? BoardState.landed : null;
}

typedef _OnBoard = ({Trip trip, BoardState state, DateTime departure});

/// The flight the board shows at [now]: the one in the air, else the next
/// one boarding, else one that just landed, else the next to depart, with
/// the other flights on the board as its [BoardSnapshot.next]. Null when no
/// trip has a flight ahead. [private], while the app lock is on, keeps the
/// countdowns and drops everything else.
BoardSnapshot? boardSnapshot(List<Trip> trips, DateTime now, {List<Luggage> luggages = const [], bool private = false}) {
  final onBoard = <_OnBoard>[
    for (final trip in trips)
      if (boardState(trip, now) case final state?) (trip: trip, state: state, departure: effectiveDeparture(trip)!),
  ]..sort((a, b) => a.departure.compareTo(b.departure));
  final chosen =
      onBoard.firstWhereOrNull((e) => e.state == BoardState.inFlight) ??
      onBoard.firstWhereOrNull((e) => e.state == BoardState.boarding) ??
      onBoard.firstWhereOrNull((e) => e.state == BoardState.landed) ??
      onBoard.firstOrNull;
  if (chosen == null) return null;
  final next = [for (final other in onBoard.where((e) => e != chosen).take(boardNextFlights)) _flight(other, luggages, private: private)];
  return _flight(chosen, luggages, private: private, next: next);
}

/// [entry]'s flight as the widgets show it, with [next] after it.
BoardSnapshot _flight(_OnBoard entry, List<Luggage> luggages, {required bool private, List<BoardSnapshot> next = const []}) {
  final trip = entry.trip;
  final scheduled = parseIso(trip.departureAt);
  final arrival = parseIso(trip.arrivalAt);
  if (private) {
    return BoardSnapshot(state: entry.state, private: true, departure: entry.departure, arrival: arrival, next: next);
  }

  final bags = luggages.where((bag) => bag.tripId == trip.id).toList();
  final from = _orNull(trip.fromAirportCode?.toUpperCase());
  final to = _orNull(trip.toAirportCode?.toUpperCase());
  return BoardSnapshot(
    state: entry.state,
    private: false,
    departure: entry.departure,
    scheduledDeparture: scheduled != null && scheduled != entry.departure ? scheduled : null,
    arrival: arrival,
    tripId: trip.id,
    name: trip.name,
    flight: _orNull(trip.flightNumber),
    from: from,
    to: to,
    fromCity: from == null ? null : _orNull(resolveAirportCode(from)?.city),
    toCity: to == null ? null : _orNull(resolveAirportCode(to)?.city),
    gate: _orNull(trip.gate),
    terminal: _orNull(trip.terminal),
    seat: _seatFor(trip, bags),
    bags: bags.length,
    bagsPacked: bags.where((bag) => bag.itemCount > 0).length,
    departureZone: _orNull(trip.departureZone),
    arrivalZone: _orNull(trip.arrivalZone),
    next: next,
  );
}

/// The seat on a boarding pass scanned into one of the trip's bags: one
/// for this flight if there is one, else the first.
String? _seatFor(Trip trip, List<Luggage> bags) {
  final passes = [
    for (final bag in bags)
      if (bag.boardingPass case final raw? when raw.isNotEmpty) ?parseBoardingPass(raw),
  ].where((pass) => pass.seat.isNotEmpty);
  final flight = trip.flightNumber?.replaceAll(' ', '').toUpperCase();
  final pass = passes.firstWhereOrNull((pass) => pass.flight.replaceAll(' ', '').toUpperCase() == flight) ?? passes.firstOrNull;
  return pass?.seat;
}

String? _orNull(String? text) => text == null || text.trim().isEmpty ? null : text.trim();
