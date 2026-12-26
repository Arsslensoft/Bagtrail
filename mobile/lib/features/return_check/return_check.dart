/// The return check: everything that went out in an outgoing trip's bags,
/// against what is in the return trip's bags, so nothing is left at the
/// hotel. Items can also be ticked by hand, for travellers who don't scan
/// on the way back, or marked as left on purpose (used up, given away).
library;

import 'package:collection/collection.dart';

import '../../core/json.dart';
import '../../core/time.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../utils/item_match.dart';

/// The two marks a traveller can put on an item by hand.
enum ReturnMark { ticked, leaving }

class ReturnMarks {
  const ReturnMarks({this.ticked = const [], this.leaving = const []});

  factory ReturnMarks.fromJson(JsonMap json) => ReturnMarks(
    ticked: [for (final key in asList(json['ticked'])) ?asString(key)],
    leaving: [for (final key in asList(json['leaving'])) ?asString(key)],
  );

  /// Item keys ticked as packed by hand.
  final List<String> ticked;

  /// Item keys staying behind on purpose.
  final List<String> leaving;

  List<String> of(ReturnMark mark) => switch (mark) {
    ReturnMark.ticked => ticked,
    ReturnMark.leaving => leaving,
  };

  JsonMap toJson() => {'ticked': ticked, 'leaving': leaving};
}

enum ReturnStatus { packed, ticked, leaving, missing }

class ReturnLine {
  const ReturnLine({required this.item, required this.packed, required this.packedIn, required this.status});

  final TripItem item;

  /// How many the return bags hold.
  final int packed;

  /// Return bags they are in.
  final List<String> packedIn;
  final ReturnStatus status;
}

class ReturnCheck {
  const ReturnCheck({required this.lines, required this.extra, required this.missing});

  final List<ReturnLine> lines;

  /// In the return bags but not on the way out: bought or given on the trip.
  final List<({Luggage luggage, Product product})> extra;
  final int missing;
}

ReturnCheck compareTrips(List<Luggage> outbound, List<Luggage> back, ReturnMarks marks) {
  final items = tripItems(outbound);
  final result = matchItems([for (final item in items) Wanted(key: item.key, quantity: item.quantity, barcodes: item.barcodes)], back);

  final lines = [
    for (final (i, item) in items.indexed)
      ReturnLine(
        item: item,
        packed: result.found[i].count,
        packedIn: result.found[i].bags,
        status: result.found[i].count >= item.quantity
            ? ReturnStatus.packed
            : marks.leaving.contains(item.key)
            ? ReturnStatus.leaving
            : marks.ticked.contains(item.key)
            ? ReturnStatus.ticked
            : ReturnStatus.missing,
      ),
  ];

  final extra = [
    for (final (:luggage, :productId) in result.unmatched)
      if (luggage.products.firstWhereOrNull((p) => p.id == productId) case final product?) (luggage: luggage, product: product),
  ];

  return ReturnCheck(lines: lines, extra: extra, missing: lines.where((l) => l.status == ReturnStatus.missing).length);
}

String _code(String? value) => (value ?? '').trim().toUpperCase();

/// When the trip leaves, in milliseconds, or NaN when it has no date, as `Date.parse` gives it.
double _departs(Trip trip) => parseIso(trip.departureAt)?.millisecondsSinceEpoch.toDouble() ?? double.nan;

bool _isOutgoing(Trip trip) => trip.direction != TripDirection.incoming;

/// 2 when the outgoing trip landed where the return leaves from, plus 1 when it left from where the return lands.
int _routeScore(Trip back, Trip out) {
  final from = _code(back.fromAirportCode);
  final to = _code(back.toAirportCode);
  return (from.isNotEmpty && _code(out.toAirportCode) == from ? 2 : 0) + (to.isNotEmpty && _code(out.fromAirportCode) == to ? 1 : 0);
}

/// `departs(t) || 0`: a trip without a date sorts as the oldest.
double _orZero(double value) => value.isNaN ? 0 : value;

/// Outgoing trips a return trip could bring the traveller back from, likeliest first.
List<Trip> outboundCandidates(Trip back, List<Trip> trips) {
  final backAt = _departs(back);
  // `!(departs(t) > backAt)`: a comparison with NaN is false, so trips without dates stay in.
  final candidates = trips.where((t) => t.id != back.id && _isOutgoing(t) && !(_departs(t) > backAt)).toList();
  mergeSort(
    candidates,
    compare: (a, b) {
      final byRoute = _routeScore(back, b) - _routeScore(back, a);
      if (byRoute != 0) return byRoute;
      final byDate = _orZero(_departs(b)).compareTo(_orZero(_departs(a)));
      if (byDate != 0) return byDate;
      return b.createdAt.compareTo(a.createdAt);
    },
  );
  return candidates;
}

/// The outgoing trip a return trip is checked against: the one picked for
/// it, else the only candidate, else the likeliest one by route. Null when
/// there is no good guess, so the traveller picks.
Trip? outboundFor(Trip back, List<Trip> trips) {
  if (back.direction != TripDirection.incoming) return null;
  final pickedId = back.outboundTripId;
  final picked = pickedId == null || pickedId.isEmpty ? null : trips.firstWhereOrNull((t) => t.id == pickedId);
  if (picked != null) return picked;
  final candidates = outboundCandidates(back, trips);
  if (candidates.length == 1) return candidates[0];
  return candidates.firstWhereOrNull((t) => _routeScore(back, t) > 0);
}

/// The return trip whose check compares with this outgoing trip, if any.
Trip? returnTripFor(Trip outbound, List<Trip> trips) =>
    trips.firstWhereOrNull((t) => t.direction == TripDirection.incoming && outboundFor(t, trips)?.id == outbound.id);

/// Creates the way back: the route reversed, linked to the outgoing trip,
/// with each bag copied empty so items can be scanned straight into it.
Trip planReturnTrip(TripsRepository trips, Trip outbound, List<Luggage> bags) {
  final trip = trips.createTrip(
    name: '${outbound.name} (return)',
    color: outbound.color,
    direction: TripDirection.incoming,
    fromAirportCode: outbound.toAirportCode,
    toAirportCode: outbound.fromAirportCode,
    outboundTripId: outbound.id,
  );
  for (final bag in bags) {
    trips.createLuggage(
      tripId: trip.id,
      name: bag.name,
      description: bag.description,
      color: bag.color,
      kind: bag.kind,
      emptyWeightKg: bag.emptyWeightKg,
      allowanceKg: bag.allowanceKg,
    );
  }
  return trip;
}
