/// The letter asking the airline and the airports to keep their CCTV and
/// baggage-handling records.
library;

import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/trip_time.dart';
import 'checks.dart';
import 'models.dart';
import 'seal.dart';
import 'store.dart';

const _problems = {
  ArrivalOutcome.notMyBag: 'my baggage tag was on a bag that is not mine',
  ArrivalOutcome.noTag: 'my bag came off the belt without its tag',
  ArrivalOutcome.missing: 'my bag did not arrive',
  ArrivalOutcome.tampered:
      'my bag arrived with the seal on its zips broken, missing or changed, or a different weight from the one I recorded',
};

/// `2026-10-13 07:58 UTC`.
String _utc(String iso) {
  final time = parseIso(iso);
  final text = time == null ? iso : isoString(time);
  return '${text.substring(0, text.length < 16 ? text.length : 16).replaceFirst('T', ' ')} UTC';
}

bool _isSet(String? text) => text != null && text.isNotEmpty;

/// When the bags were at the desk: where the phone was found there, or the
/// first photo taken there, else the first seal made there. Photos taken at
/// home say nothing about the desk; records from before the seal at home
/// took every photo at the desk.
String? _checkInTime(GuardRecord record) {
  final atHome = homeSeal(record) != null;
  final times = [
    if (record.desk?.location?.at case final at? when at.isNotEmpty) at,
    for (final bag in record.bags)
      for (final photo in bag.photos)
        if (!atHome || photo.kind == PhotoKind.scale || photo.kind == PhotoKind.tag) photo.takenAt,
  ]..sort();
  return times.firstOrNull ??
      record.seals.where((s) => !isHomeSeal(s)).firstOrNull?.sealedAt ??
      (atHome ? null : currentSeal(record)?.sealedAt);
}

/// A letter asking the airline and the airports to keep their CCTV and
/// baggage-handling records. Footage is recorded over within weeks, so it
/// has to be asked for early, with times and places precise enough to find
/// it. Days are told on each airport's clock, which is the day its footage
/// and baggage records are filed under: the departure's in the trip's
/// departure zone, the carousel's in its arrival zone, or for a trip that
/// keeps none, on the phone's ([phone]) clock.
({String subject, String body}) cctvRequest(Trip trip, List<Luggage> luggages, GuardRecord record, {DateTime? now, String? phone}) {
  final pass = tripBoardingPass(luggages);
  final name = pass?.passengerName.replaceFirst('/', ' ') ?? '';
  final flight = pass?.flight ?? trip.flightNumber;
  final from = pass?.fromAirport ?? trip.fromAirportCode?.toUpperCase();
  final to = pass?.toAirport ?? trip.toAirportCode?.toUpperCase();
  // The day by the clock, not the boarding pass's, which has no year.
  final date = flightDate(trip.departureAt, zone: trip.departureZone, phone: phone) ?? pass?.dayLabel(now: now);
  final tags = [
    for (final bag in checkedBags(luggages, record))
      if (_isSet(bag.evidence.tagNumber)) formatBaggageTag(bag.evidence.tagNumber!),
  ];
  final at = _checkInTime(record);
  final problem = record.arrivals.reversed.where((a) => _problems.containsKey(a.outcome)).firstOrNull;
  final seal = currentSeal(record);
  final route = _isSet(from) && _isSet(to);
  final desk = record.desk?.desk;

  // As in the Capacitor app, a line is left out when what it is about is
  // unknown, but kept empty when that is known and blank.
  String? line(String? about, String text) => about == null ? null : (about.isEmpty ? '' : text);

  final lines = <String?>[
    'Dear Sir or Madam,',
    '',
    'I am writing to ask you to preserve CCTV footage and baggage-handling records that show my checked baggage.',
    '',
    line(name, 'Passenger: $name'),
    line(pass?.pnr, 'Booking reference: ${pass?.pnr}'),
    line(flight, 'Flight: $flight${route ? ' from $from to $to' : ''}${_isSet(date) ? ' on $date' : ''}'),
    'Check-in: ${_isSet(desk) ? 'desk $desk' : 'the check-in desk'}${_isSet(from) ? ' at $from' : ''}${at != null && at.isNotEmpty ? ', around ${_utc(at)}' : ''}',
    if (tags.isNotEmpty) 'Bag tag number${tags.length > 1 ? 's' : ''}: ${tags.join(', ')}',
    '',
    if (problem != null) ...[
      'On arrival${_isSet(to) ? ' at $to' : ''} on ${flightDate(problem.at, zone: trip.arrivalZone, phone: phone) ?? problem.at}, ${_problems[problem.outcome]}.',
      '',
    ],
    'Please keep, and do not overwrite or delete, all CCTV recordings of the check-in area, the baggage drop and the baggage-handling areas${route ? ' at $from and $to' : ''} for my flight, together with the baggage reconciliation and scan records for the tag numbers above, until this matter is resolved. Where I appear in the footage, I also ask for a copy of it under the applicable data protection law (for example, Article 15 of the GDPR).',
    '',
    if (seal != null) ...['At check-in I recorded my bags in a sealed record (fingerprint ${seal.sha256}), which I can provide.', ''],
    'Please confirm in writing that the footage and records will be preserved.',
    '',
    'Yours faithfully,',
    name,
  ];
  return (
    subject: 'Request to preserve CCTV and baggage records${_isSet(flight) ? ': flight $flight' : ''}${_isSet(date) ? ' on $date' : ''}',
    body: lines.whereType<String>().join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(),
  );
}
