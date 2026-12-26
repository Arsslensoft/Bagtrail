import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import 'allowance.dart';
import 'rules.dart';
import 'weights.dart';

/// The bag's weight against its limit, and what security will object to.
class BagAllowanceCheck {
  const BagAllowanceCheck({required this.allowance, required this.weight, required this.findings});

  final BagAllowance allowance;
  final BagWeight weight;
  final List<RuleFinding> findings;

  /// True when the bag weighs more than its limit.
  bool get over {
    final limit = allowance.limitKg;
    return limit != null && weight.totalKg > limit;
  }
}

BagAllowanceCheck checkBagAllowance(Luggage luggage, [Trip? trip]) =>
    BagAllowanceCheck(allowance: resolveAllowance(luggage, trip), weight: bagWeight(luggage), findings: checkBagRules(luggage));

/// The allowance check of a bag, by luggage id; null when the bag doesn't exist.
/// It follows the bag and its trip as they change.
final bagAllowanceProvider = Provider.family<BagAllowanceCheck?, String>((ref, luggageId) {
  final luggage = ref.watch(luggageProvider(luggageId));
  if (luggage == null) return null;
  return checkBagAllowance(luggage, ref.watch(tripProvider(luggage.tripId)));
});

/// The bag settings the allowance card and sheet change. Each rebuilds
/// [bagAllowanceProvider], as the bag's record is written.
extension BagAllowanceSettings on TripsRepository {
  /// Whether the bag goes in the hold or the cabin; null when not yet known.
  Luggage setBagKind(String luggageId, LuggageKind? kind) => updateLuggage(luggageId, (luggage) => luggage.copyWith(kind: kind));

  /// The empty bag's weight; null to assume a typical one.
  Luggage setEmptyWeightKg(String luggageId, double? kg) => updateLuggage(luggageId, (luggage) => luggage.copyWith(emptyWeightKg: kg));

  /// The traveller's own limit from their ticket; null to use the airline's.
  Luggage setAllowanceKg(String luggageId, double? kg) => updateLuggage(luggageId, (luggage) => luggage.copyWith(allowanceKg: kg));
}
