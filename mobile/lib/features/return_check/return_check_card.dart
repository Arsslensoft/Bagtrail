import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import 'return_check.dart';
import 'store.dart';

/// Shared by [ReturnCheckCard] and the return check page's header, so the
/// icon flies from one to the other. [tripId] is the return trip's.
String returnCheckHeroTag(String tripId) => 'return-check-$tripId';

String _notPacked(int n) => '$n item${n == 1 ? '' : 's'} not packed yet';

/// On a return trip, leads to its return check. On an outgoing trip with
/// packed bags, leads to the check on its return trip, or plans that trip
/// (`ReturnCheckCard.tsx`). Shows nothing where there is nothing to compare.
class ReturnCheckCard extends ConsumerStatefulWidget {
  const ReturnCheckCard({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<ReturnCheckCard> createState() => _ReturnCheckCardState();
}

class _ReturnCheckCardState extends ConsumerState<ReturnCheckCard> {
  /// A second tap before the page changes would plan a second trip.
  bool _planned = false;

  void _open(String tripId) => context.push(Routes.returnCheck(tripId));

  void _plan(Trip trip, List<Luggage> bags) {
    if (_planned) return;
    _planned = true;
    final created = planReturnTrip(ref.read(tripsRepositoryProvider), trip, bags);
    _open(created.id);
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(tripProvider(widget.tripId));
    if (trip == null) return const SizedBox.shrink();
    final trips = ref.watch(tripsProvider);
    final all = ref.watch(luggagesProvider);
    List<Luggage> bagsOf(Trip t) => all.where((l) => l.tripId == t.id).toList();
    final bags = bagsOf(trip);

    final incoming = trip.direction == TripDirection.incoming;
    final back = incoming ? trip : returnTripFor(trip, trips);
    final marks = back == null ? const ReturnMarks() : ref.watch(returnMarksProvider(back.id));

    if (incoming) {
      final outbound = outboundFor(trip, trips);
      if (outbound == null && outboundCandidates(trip, trips).isEmpty) return const SizedBox.shrink();
      final missing = outbound == null ? 0 : compareTrips(bagsOf(outbound), bags, marks).missing;
      final status = outbound == null
          ? 'Pick the trip you flew out on'
          : missing > 0
          ? _notPacked(missing)
          : 'Everything from ${outbound.name} is packed';
      return _card(status: status, warn: missing > 0, heroTag: returnCheckHeroTag(trip.id), onTap: () => _open(trip.id));
    }

    if (!bags.any((l) => l.products.isNotEmpty)) return const SizedBox.shrink();

    if (back == null) {
      return _card(status: 'Plan the way back, so nothing is left behind', onTap: () => _plan(trip, bags));
    }

    final missing = compareTrips(bags, bagsOf(back), marks).missing;
    return _card(
      status: missing > 0 ? '${back.name}: ${_notPacked(missing)}' : '${back.name}: everything packed',
      warn: missing > 0,
      heroTag: returnCheckHeroTag(back.id),
      onTap: () => _open(back.id),
    );
  }

  Widget _card({required String status, required VoidCallback onTap, bool warn = false, Object? heroTag}) =>
      LinkCard(icon: Icons.fact_check_outlined, title: 'Return check', status: status, warn: warn, heroTag: heroTag, onTap: onTap);
}
