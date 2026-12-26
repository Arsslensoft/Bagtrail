/// What the record says about the trip's bags: which go in the hold, what
/// to raise with the check-in agent, what still stops a seal, and which bag
/// a tag read at the carousel belongs to.
library;

import 'package:collection/collection.dart';

import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/boarding_pass.dart';
import 'models.dart';

/// A bag of the trip together with what was recorded for it.
class RecordedBag {
  const RecordedBag({required this.luggage, required this.evidence});

  final Luggage luggage;
  final BagEvidence evidence;
}

BagEvidence evidenceFor(GuardRecord record, String luggageId) =>
    record.bags.firstWhereOrNull((b) => b.luggageId == luggageId) ?? BagEvidence(luggageId: luggageId);

/// Whether a bag goes in the hold. Records from before bags were picked count the ones with a tag number.
bool isChecked(BagEvidence evidence) => evidence.checked ?? (evidence.tagNumber ?? '').isNotEmpty;

/// The bags going in the hold, in trip order. A tag number may still be missing: stubs often come at the end.
List<RecordedBag> checkedBags(List<Luggage> luggages, GuardRecord record) => [
  for (final luggage in luggages)
    if (evidenceFor(record, luggage.id) case final evidence when isChecked(evidence)) RecordedBag(luggage: luggage, evidence: evidence),
];

/// Checked bags that have their tag number.
List<RecordedBag> taggedBags(List<Luggage> luggages, GuardRecord record) =>
    checkedBags(luggages, record).where((bag) => (bag.evidence.tagNumber ?? '').isNotEmpty).toList();

/// The first boarding pass scanned into any bag of the trip.
BoardingPassData? tripBoardingPass(List<Luggage> luggages) {
  for (final luggage in luggages) {
    final raw = luggage.boardingPass;
    final pass = raw == null || raw.isEmpty ? null : parseBoardingPass(raw);
    if (pass != null) return pass;
  }
  return null;
}

/// The airline flying the trip: from the boarding pass, else from the flight number.
String? tripCarrier(Trip trip, List<Luggage> luggages) {
  final carrier = tripBoardingPass(luggages)?.carrier ?? '';
  if (carrier.isNotEmpty) return carrier.trim().toUpperCase();
  final flight = trip.flightNumber?.trim().toUpperCase();
  return flight == null ? null : RegExp(r'^([A-Z0-9]{2})\s?\d').firstMatch(flight)?.group(1);
}

enum WarningLevel { error, warning }

class GuardWarning {
  const GuardWarning({required this.id, required this.level, required this.message});

  final String id;
  final WarningLevel level;
  final String message;

  @override
  String toString() => 'GuardWarning($id, ${level.name}: $message)';
}

/// How far the phone was from the departure airport when the bags were recorded, when that is known.
class AirportDistance {
  const AirportDistance({required this.code, required this.km});

  final String code;
  final double km;
}

/// Beyond this, the phone was probably not at the airport. Big airports span a few kilometres.
const airportRadiusKm = 15;

/// Things worth raising with the check-in agent before walking away from the desk.
List<GuardWarning> runChecks(Trip trip, List<Luggage> luggages, GuardRecord record, [AirportDistance? distance]) {
  final warnings = <GuardWarning>[];
  final bags = taggedBags(luggages, record);
  final carrier = tripCarrier(trip, luggages);

  final byTag = <String, List<String>>{};
  for (final bag in bags) {
    byTag.putIfAbsent(bag.evidence.tagNumber!, () => []).add(bag.luggage.name);
  }
  for (final MapEntry(key: tag, value: names) in byTag.entries) {
    if (names.length > 1) {
      warnings.add(
        GuardWarning(
          id: 'duplicate-$tag',
          level: WarningLevel.error,
          message:
              '${names.join(' and ')} have the same tag number, ${formatBaggageTag(tag)}. Every bag gets its own tag, so check the stubs with the agent.',
        ),
      );
    }
  }

  for (final RecordedBag(:luggage, :evidence) in bags) {
    final info = parseBaggageTag(evidence.tagNumber!);
    if (info == null) continue;
    if (info.typeDigit == '4' || info.typeDigit == '5') {
      warnings.add(
        GuardWarning(
          id: 'type-${luggage.id}',
          level: WarningLevel.warning,
          message:
              "The tag on ${luggage.name} is marked as ${info.typeLabel.toLowerCase()} baggage, not a passenger's bag. Ask the agent to print a new one.",
        ),
      );
    }
    final airline = info.airline;
    if (airline != null && carrier != null && airline.iata != carrier) {
      warnings.add(
        GuardWarning(
          id: 'airline-${luggage.id}',
          level: WarningLevel.warning,
          message:
              'The tag on ${luggage.name} was issued by ${airline.name} (${airline.iata}), but you fly with $carrier. That is normal on a codeshare or a connection; otherwise ask the agent to check it.',
        ),
      );
    }
  }

  if (distance != null && distance.km > airportRadiusKm) {
    warnings.add(
      GuardWarning(
        id: 'location',
        level: WarningLevel.warning,
        message:
            'Your phone was about ${distance.km.round()} km from ${distance.code} when you recorded your bags. The record is most convincing when it is made at the check-in desk.',
      ),
    );
  }

  return warnings;
}

bool _hasPhoto(BagEvidence evidence, PhotoKind kind) => evidence.photos.any((p) => p.kind == kind);

/// What still stops the record from being sealed, as sentences for the traveller. Only a photo of each bag is required.
List<String> sealBlockers(List<Luggage> luggages, GuardRecord record) {
  final bags = checkedBags(luggages, record);
  if (bags.isEmpty) return ['Pick the bags you are checking in.'];
  return [
    for (final bag in bags)
      if (!_hasPhoto(bag.evidence, PhotoKind.bag)) 'Take a photo of ${bag.luggage.name}.',
  ];
}

/// What would make the seal at home stronger, before the bags leave.
List<String> homeSuggestions(List<Luggage> luggages, GuardRecord record) => [
  for (final RecordedBag(:luggage, :evidence) in checkedBags(luggages, record)) ...[
    if (!_hasPhoto(evidence, PhotoKind.packed)) 'Photograph ${luggage.name} open and packed, before you close it.',
    if (evidence.closure == null) 'Close ${luggage.name} with a numbered zip tie, tape or lock.',
    if (evidence.closure != null && !_hasPhoto(evidence, PhotoKind.closure))
      'Photograph the seal on ${luggage.name}, with its number readable.',
  ],
];

/// Steps at the desk that make the record stronger but are not required. A
/// missing tag number can be added after sealing. None needs the camera.
List<String> sealSuggestions(List<Luggage> luggages, GuardRecord record) => [
  for (final RecordedBag(:luggage, :evidence) in checkedBags(luggages, record)) ...[
    if ((evidence.tagNumber ?? '').isEmpty) 'Add the tag number for ${luggage.name} when you get the claim stub.',
    if (evidence.weightKg == null) 'Note the weight on the desk scale for ${luggage.name}.',
  ],
  if ((record.desk?.desk ?? '').isEmpty) 'Note the check-in desk number.',
];

/// Which recorded bag a tag read at the carousel belongs to, if any.
RecordedBag? findBagByTag(List<Luggage> luggages, GuardRecord record, String scanned) {
  final digits = scanned.replaceAll(RegExp(r'\D'), '');
  return taggedBags(luggages, record).firstWhereOrNull((bag) => bag.evidence.tagNumber == digits);
}

/// Outcomes that mean the traveller should report it before leaving the baggage hall.
const alarming = {ArrivalOutcome.notMyBag, ArrivalOutcome.noTag, ArrivalOutcome.missing, ArrivalOutcome.tampered};

/// The latest carousel check for a bag.
ArrivalCheck? lastArrivalFor(GuardRecord record, String luggageId) => record.arrivals.lastWhereOrNull((a) => a.luggageId == luggageId);
