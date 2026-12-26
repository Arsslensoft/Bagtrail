import 'package:collection/collection.dart';

import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/boarding_pass.dart';
import 'airlines.dart';

/// Where a bag's weight limit comes from.
enum AllowanceSource {
  /// The traveller entered it from their ticket.
  yours,

  /// The airline's typical limit for this class.
  airline,

  /// The most common limit, as the airline is unknown or not listed.
  typical,
}

class BagAllowance {
  const BagAllowance({
    required this.rules,
    required this.cabinClass,
    required this.source,
    this.kind,
    this.airlineCode,
    this.airlineName,
    this.limitKg,
    this.noWeightLimit = false,
  });

  final LuggageKind? kind;

  /// Two-character IATA airline code, when one could be found.
  final String? airlineCode;
  final String? airlineName;

  /// The airline's typical limits, or the most common ones when it is not listed.
  final AirlineRules rules;
  final CabinClass cabinClass;

  /// The weight limit for this bag. Null when there is none ([noWeightLimit]),
  /// or until the bag's kind is known.
  final double? limitKg;

  /// True when the airline sets no weight limit for this bag, as many do for cabin bags.
  final bool noWeightLimit;
  final AllowanceSource source;
}

const _classByLabel = {'First Class': CabinClass.first, 'Business': CabinClass.business, 'Premium Economy': CabinClass.premium};

/// `BA 234`, `u21234` → `BA`, `U2`.
String? airlineFromFlightNumber(String? flightNumber) =>
    RegExp(r'^\s*([A-Z0-9]{2})\s?\d', caseSensitive: false).firstMatch(flightNumber ?? '')?.group(1)!.toUpperCase();

/// The airline and cabin from the bag's boarding pass, else the trip's flight number, else the bag tag.
({String? code, CabinClass cabinClass}) _findAirline(Luggage luggage, Trip? trip) {
  final boardingPass = luggage.boardingPass;
  final pass = boardingPass == null || boardingPass.isEmpty ? null : parseBoardingPass(boardingPass);
  if (pass != null && pass.carrier.isNotEmpty) {
    return (code: pass.carrier.toUpperCase(), cabinClass: _classByLabel[pass.compartmentLabel] ?? CabinClass.economy);
  }
  final fromFlight = airlineFromFlightNumber(trip?.flightNumber);
  if (fromFlight != null) return (code: fromFlight, cabinClass: CabinClass.economy);
  final tag = luggage.baggageTag;
  final fromTag = tag == null || tag.isEmpty ? null : parseBaggageTag(tag)?.airline?.iata;
  return (code: fromTag, cabinClass: CabinClass.economy);
}

String? _airlineName(String code) => iataAirlines.values.firstWhereOrNull((a) => a.iata == code)?.name;

BagAllowance resolveAllowance(Luggage luggage, [Trip? trip]) {
  final (:code, :cabinClass) = _findAirline(luggage, trip);
  final listed = code == null ? null : airlines[code];
  final rules = listed ?? typicalRules;
  final kind = luggage.kind;
  final typicalLimit = switch (kind) {
    LuggageKind.checked => checkedLimitKg(rules, cabinClass),
    LuggageKind.cabin => cabinLimitKg(rules, cabinClass),
    null => null,
  };
  final yours = luggage.allowanceKg != null;
  return BagAllowance(
    kind: kind,
    airlineCode: code,
    airlineName: listed?.name ?? (code == null ? null : _airlineName(code)),
    rules: rules,
    cabinClass: cabinClass,
    limitKg: yours ? luggage.allowanceKg : typicalLimit,
    noWeightLimit: !yours && kind == LuggageKind.cabin && typicalLimit == null,
    source: yours
        ? AllowanceSource.yours
        : listed != null
        ? AllowanceSource.airline
        : AllowanceSource.typical,
  );
}
