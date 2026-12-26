import 'package:intl/intl.dart';

import '../core/time.dart';
import '../core/time_zones.dart';
import '../models/trip.dart';

/// A trip is in the past once its arrival (or, failing that, its departure, delay and all) has gone by. Undated trips never are.
bool isTripPast(Trip trip, DateTime now) {
  final end = parseIso(trip.arrivalAt) ?? effectiveDeparture(trip);
  return end != null && end.isBefore(now);
}

/// When the trip departs, or null when it has no date.
DateTime? departureTime(Trip trip) => parseIso(trip.departureAt);

/// When the flight now leaves: the delayed time the traveller typed in, or
/// the scheduled one. Every reminder and the departure board go by it.
DateTime? effectiveDeparture(Trip trip) => parseIso(trip.estimatedDepartureAt) ?? parseIso(trip.departureAt);

/// [instant], a moment of a flight, as the clocks where it happens read
/// it: those of [zone], the zone the trip keeps for that end of the flight,
/// or for a trip from before trips kept zones (or with one this phone
/// doesn't know), those of the phone's [phone] zone, as such trips always
/// read. A null [phone] is the phone's clock as Dart reads it. Every flight
/// time and date the app shows comes from here.
DateTime flightClock(DateTime instant, {String? zone, String? phone}) => clockIn(instant, zoneNamed(zone) == null ? phone : zone);

/// `UTC+9` when the clocks of [zone] read [instant] differently from the
/// phone's ([phone]), so that a flight time shown on its airport's clock
/// can't be taken for one on the phone's. Null when they read the same, as
/// in another zone with the same offset then, and for a trip that keeps no
/// zone, whose times are the phone's.
String? flightZoneHint(DateTime instant, {String? zone, String? phone}) {
  if (zoneNamed(zone) == null) return null;
  final there = offsetAt(instant, zone);
  return there == offsetAt(instant, phone) ? null : utcOffsetLabel(there);
}

/// `Thu 15 Oct` (in the phone's locale), with the year added when it is
/// not the current one. A flight's date reads in its zone, as
/// [flightClock] reads it; any other time, without [zone] and [phone], on
/// the phone's clock.
String formatTripDate(String iso, {DateTime? now, String? zone, String? phone}) {
  final instant = parseIso(iso);
  if (instant == null) return '';
  final date = flightClock(instant, zone: zone, phone: phone);
  final sameYear = date.year == flightClock(now ?? DateTime.now(), zone: zone, phone: phone).year;
  return (sameYear ? DateFormat.MMMEd() : DateFormat.yMMMEd()).format(date);
}

/// `08:40` in the phone's locale, or `08:40 AM` where clocks have 12 hours.
/// A flight's time reads in its zone, as [flightClock] reads it; any other
/// time, without [zone] and [phone], on the phone's clock.
String formatClock(String iso, {String? zone, String? phone}) {
  final instant = parseIso(iso);
  if (instant == null) return '';
  return DateFormat(_twoDigitHour(DateFormat.jm().pattern ?? 'HH:mm')).format(flightClock(instant, zone: zone, phone: phone));
}

/// A flight's time as [formatClock] writes it, and its zone as
/// [flightZoneHint] tells it, apart, for a screen that sets the zone
/// smaller than the time.
typedef FlightClockText = ({String clock, String? hint});

/// [iso]'s time on its flight's clock, with its zone when the phone's
/// clock reads differently; null without a time.
FlightClockText? flightClockText(String? iso, {String? zone, String? phone}) {
  final instant = parseIso(iso);
  if (iso == null || instant == null) return null;
  return (clock: formatClock(iso, zone: zone, phone: phone), hint: flightZoneHint(instant, zone: zone, phone: phone));
}

/// A flight's time as [formatClock] writes it, followed by its zone, like
/// `10:30 UTC+9`, when the phone's clock reads differently
/// ([flightZoneHint]).
String formatFlightClock(String iso, {String? zone, String? phone}) {
  final text = flightClockText(iso, zone: zone, phone: phone);
  return text == null ? '' : [text.clock, ?text.hint].join(' ');
}

/// The day of a flight, `2026-10-13`, as the clocks where it happens read
/// it ([flightClock]): a 22:30 departure from São Paulo leaves on the
/// 13th, though it is already the 14th in UTC. Null when [iso] isn't a
/// date.
String? flightDate(String? iso, {String? zone, String? phone}) {
  final instant = parseIso(iso);
  return instant == null ? null : isoDate(flightClock(instant, zone: zone, phone: phone));
}

/// The locale's time pattern with the hour in two digits, as JavaScript's
/// `hour: '2-digit'` shows it. Text in quotes, like the "h" in
/// `HH 'h' mm`, stays as it is.
String _twoDigitHour(String pattern) {
  final parts = pattern.split("'");
  for (var i = 0; i < parts.length; i += 2) {
    final hour = RegExp('[hHkK]+').firstMatch(parts[i]);
    if (hour == null) continue;
    if (hour[0]!.length == 1) parts[i] = parts[i].replaceRange(hour.start, hour.end, hour[0]! * 2);
    break;
  }
  return parts.join("'");
}

/// `2h 25m` between departure and arrival, when both are known and in order.
String? formatDuration(String? fromIso, String? toIso) {
  final from = parseIso(fromIso);
  final to = parseIso(toIso);
  if (from == null || to == null) return null;
  final ms = to.difference(from).inMilliseconds;
  if (ms <= 0) return null;
  final totalMinutes = (ms / 60000).round();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  return hours > 0 ? '${hours}h ${minutes.toString().padLeft(2, '0')}m' : '${minutes}m';
}

/// `2d 13h` / `4h 05m` / `12m` until departure.
String formatTimeUntil(Duration left) {
  final totalMinutes = left.isNegative ? 0 : left.inMinutes;
  final days = totalMinutes ~/ 1440;
  final hours = (totalMinutes % 1440) ~/ 60;
  final minutes = totalMinutes % 60;
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
  return '${minutes}m';
}
