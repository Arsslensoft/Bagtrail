/// IATA BCBP (Bar Coded Boarding Pass) parser, IATA Resolution 792.
///
/// The barcode on a boarding pass (PDF417 / Aztec / QR) holds a fixed-format
/// ASCII string. The mandatory section for the first leg (0-indexed):
///
///     [0]      Format code               always 'M'
///     [1]      Number of legs            '1'–'9'
///     [2:22]   Passenger name            20 chars "LASTNAME/FIRSTNAME"
///     [22]     Electronic ticket flag    'E'
///     [23:30]  PNR / booking reference   7 chars
///     [30:33]  From airport (IATA)       3 chars
///     [33:36]  To airport (IATA)         3 chars
///     [36:39]  Operating carrier         3 chars (e.g. "BA " or "EZY")
///     [39:44]  Flight number             5 chars (4 digits + literal)
///     [44:47]  Date of flight            3 chars Julian day-of-year (001–366)
///     [47]     Compartment code          1 char
///     [48:52]  Seat number               4 chars (3 digits + letter, e.g. "023A")
///     [52:57]  Check-in sequence number  5 chars
///     [57]     Passenger status          1 char
///     [58:60]  Conditional field size    2 hex chars
///
/// Minimum valid length: 60 characters.
library;

import 'package:intl/intl.dart';

import '../core/time.dart';
import '../core/time_zones.dart';

class BoardingPassData {
  const BoardingPassData({
    required this.raw,
    required this.legs,
    required this.passengerName,
    required this.lastName,
    required this.firstName,
    required this.carrier,
    required this.flightNumber,
    required this.flight,
    required this.fromAirport,
    required this.toAirport,
    required this.seat,
    required this.compartment,
    required this.compartmentLabel,
    required this.pnr,
    required this.julianDate,
    required this.date,
    required this.sequenceNumber,
  });

  /// The barcode's text.
  final String raw;

  /// Number of flight legs encoded.
  final int legs;

  /// Full name as encoded: "LASTNAME/FIRSTNAME".
  final String passengerName;
  final String lastName;
  final String firstName;

  /// IATA airline code, e.g. "BA".
  final String carrier;

  /// Numeric flight number, leading zeros stripped, e.g. "234".
  final String flightNumber;

  /// Carrier + flight, e.g. "BA234".
  final String flight;

  /// IATA 3-letter departure airport, e.g. "JFK".
  final String fromAirport;

  /// IATA 3-letter arrival airport, e.g. "LHR".
  final String toAirport;

  /// Seat number with leading zeros removed, e.g. "23A".
  final String seat;

  /// Compartment code from the barcode, e.g. "Y".
  final String compartment;

  /// Human-readable cabin label.
  final String compartmentLabel;

  /// PNR / booking reference.
  final String pnr;

  /// Julian day-of-year as encoded, e.g. "078".
  final String julianDate;

  /// Month and day from the Julian day, e.g. "Mar 19". The year is not encoded in the barcode.
  ///
  /// Read in the leap year 2000, as boardingPass.ts did, so it is a day
  /// early after February in other years. Keep it so: tag guard's seal
  /// manifests hold this text and are hashed, so a change would make every
  /// record sealed before it read as altered. Show [dayLabel] instead.
  final String date;

  /// Check-in sequence number, leading zeros removed, e.g. "42".
  final String sequenceNumber;

  /// The month and day of the flight, e.g. "Mar 19", read in the year
  /// nearest [now] as [guessBoardingPassDateTime] reads it, so it is the day
  /// on the pass in any year. [date] when the barcode names no such day.
  String dayLabel({DateTime? now}) {
    final day = _nearestDay(julianDate, hour: 12, minute: 0, now: now);
    return day == null ? date : DateFormat('MMM d', 'en_US').format(day);
  }
}

const _compartmentLabels = {
  'A': 'First Class',
  'C': 'Business',
  'D': 'Business',
  'F': 'First Class',
  'I': 'Business',
  'J': 'Business',
  'P': 'First Class',
  'R': 'Business',
  'W': 'Premium Economy',
  'Z': 'Business',
};

/// The day of the year, 1 to 366, or null when [julian] isn't one.
int? _dayOfYear(String julian) {
  final day = int.tryParse(julian.trim());
  return day == null || day < 1 || day > 366 ? null : day;
}

/// The Julian day as a month and day, with no year, since the barcode has
/// none and a guessed one could be wrong. Uses a leap year, so day 366 reads.
String _julianToDate(String julian) {
  final day = _dayOfYear(julian);
  if (day == null) return julian;
  return DateFormat('MMM d', 'en_US').format(DateTime(2000, 1, day));
}

bool _isLeapYear(int year) => year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

/// The day of the year at [hour]:[minute] local time, in whichever of last
/// year, this year and next year puts it nearest [now]. A pass is scanned
/// close to its flight, so day 3 read on 28 December is next January's,
/// and day 360 read on 2 January last December's. Day 366 is only in a
/// leap year. Null when [julian] isn't a day of the year, or is day 366
/// with no leap year among the three.
DateTime? _nearestDay(String julian, {required int hour, required int minute, DateTime? now}) {
  final day = _dayOfYear(julian);
  if (day == null) return null;
  final at = now ?? DateTime.now();
  DateTime? nearest;
  for (final year in [at.year - 1, at.year, at.year + 1]) {
    if (day == 366 && !_isLeapYear(year)) continue;
    final candidate = DateTime(year, 1, day, hour, minute);
    if (nearest == null || candidate.difference(at).abs() < nearest.difference(at).abs()) nearest = candidate;
  }
  return nearest;
}

/// Places the day of the year in the year nearest [now] at [hour]:[minute]
/// on the clocks of [zone], the flight's departure zone, or the phone's
/// without one, as an ISO datetime, or null when [julian] isn't a day of
/// the year.
String? guessBoardingPassDateTime(String julian, {int hour = 12, int minute = 0, DateTime? now, String? zone}) {
  final day = _nearestDay(julian, hour: hour, minute: minute, now: now);
  return day == null ? null : isoString(instantAt(day, zone));
}

String _stripLeadingZeros(String value) => value.replaceFirstMapped(RegExp(r'^0+(\d)'), (m) => m[1]!);

String _slice(String raw, int start, int end) => raw.substring(start, end.clamp(start, raw.length));

/// Parses a boarding pass barcode, or null when it isn't a BCBP pass.
BoardingPassData? parseBoardingPass(String raw) {
  if (raw.isEmpty || raw[0] != 'M' || raw.length < 60) return null;

  final legs = int.tryParse(raw[1]);
  if (legs == null || legs < 1) return null;

  final passengerName = _slice(raw, 2, 22).trim();
  final pnr = _slice(raw, 23, 30).trim();
  final fromAirport = _slice(raw, 30, 33).trim();
  final toAirport = _slice(raw, 33, 36).trim();
  final carrier = _slice(raw, 36, 39).trim();
  final flightRaw = _slice(raw, 39, 44).trim();
  final julianDate = _slice(raw, 44, 47).trim();
  final compartment = raw[47].toUpperCase();
  final seatRaw = _slice(raw, 48, 52).trim();
  final sequenceRaw = _slice(raw, 52, 57).trim();

  // "LASTNAME/FIRSTNAME MIDDLE": split on the first slash. Some carriers
  // add a middle name or a title after a space.
  final slash = passengerName.indexOf('/');
  final lastName = slash >= 0 ? passengerName.substring(0, slash) : passengerName;
  final firstFull = slash >= 0 ? passengerName.substring(slash + 1) : '';
  final firstName = firstFull.replaceFirst(RegExp(r' .*$'), '');

  final flightNumber = _stripLeadingZeros(flightRaw.replaceAll(RegExp(r'\D'), ''));

  return BoardingPassData(
    raw: raw,
    legs: legs,
    passengerName: passengerName,
    lastName: lastName,
    firstName: firstName,
    carrier: carrier,
    flightNumber: flightNumber,
    flight: '$carrier$flightNumber',
    fromAirport: fromAirport,
    toAirport: toAirport,
    seat: _stripLeadingZeros(seatRaw),
    compartment: compartment,
    compartmentLabel: _compartmentLabels[compartment] ?? 'Economy',
    pnr: pnr,
    julianDate: julianDate,
    date: _julianToDate(julianDate),
    sequenceNumber: _stripLeadingZeros(sequenceRaw),
  );
}
