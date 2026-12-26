/// Time zones by their IANA names, like `Asia/Tokyo`: the timezone
/// package's database, the phone's own zone, and moments on the clocks of a
/// zone. Trips keep the zone of each end of a flight, so that its times read
/// as the airport's clocks show them, wherever the phone is.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

var _loaded = false;

/// Loads the time zone database, once. Every zone, old names too: Android
/// still reports some, like `Asia/Calcutta`, and other phones may have
/// written them.
void ensureTimeZones() {
  if (_loaded) return;
  tzdata.initializeTimeZones();
  _loaded = true;
}

/// The zone named [name], or null without a name or for one this database
/// doesn't know, as a phone with a newer one might have written.
tz.Location? zoneNamed(String? name) {
  if (name == null || name.isEmpty) return null;
  ensureTimeZones();
  try {
    return tz.getLocation(name);
  } on tz.LocationNotFoundException {
    return null;
  }
}

/// The phone's time zone, by the name the phone gives it, or null when it
/// can't be told or the database doesn't know it.
Future<String?> readPhoneZone() async {
  try {
    final name = (await FlutterTimezone.getLocalTimezone()).identifier;
    return zoneNamed(name) == null ? null : name;
  } on Object catch (err) {
    debugPrint("Could not tell the phone's time zone: $err");
    return null;
  }
}

/// [instant] as the clocks of [zone] read it, or as the phone's do when
/// [zone] is null or unknown: Dart's local time.
DateTime clockIn(DateTime instant, String? zone) {
  final location = zoneNamed(zone);
  return location == null ? instant.toLocal() : tz.TZDateTime.from(instant, location);
}

/// The moment the clocks of [zone] read [wallClock], to the minute, or the
/// phone's when [zone] is null or unknown. Only the year to the minute of
/// [wallClock] count, whatever zone it was made in. A time skipped when
/// the clocks go forward is taken as the same time after the change; one
/// that happens twice when they go back, as the second.
DateTime instantAt(DateTime wallClock, String? zone) {
  final location = zoneNamed(zone);
  final DateTime(:year, :month, :day, :hour, :minute) = wallClock;
  return location == null ? DateTime(year, month, day, hour, minute) : tz.TZDateTime(location, year, month, day, hour, minute);
}

/// How far ahead of UTC the clocks of [zone] are at [instant], or the
/// phone's when [zone] is null or unknown.
Duration offsetAt(DateTime instant, String? zone) => clockIn(instant, zone).timeZoneOffset;

/// `UTC+9`, `UTC-3`, `UTC+5:30`, or `UTC` itself.
String utcOffsetLabel(Duration offset) {
  final minutes = offset.inMinutes;
  if (minutes == 0) return 'UTC';
  final hours = minutes.abs() ~/ 60;
  final rest = minutes.abs() % 60;
  return 'UTC${minutes < 0 ? '-' : '+'}$hours${rest == 0 ? '' : ':${rest.toString().padLeft(2, '0')}'}';
}

/// The city a zone is named after: `Tokyo` for `Asia/Tokyo`, `Buenos Aires`
/// for `America/Argentina/Buenos_Aires`.
String zoneCity(String name) => name.split('/').last.replaceAll('_', ' ');

/// Where a zone is: `Asia`, `America · Argentina`, or nothing for `UTC`.
String zoneRegion(String name) {
  final parts = name.split('/');
  return parts.sublist(0, parts.length - 1).map((part) => part.replaceAll('_', ' ')).join(' · ');
}

/// The regions of the zones a traveller can pick. The database's other
/// names, like `US/Pacific` or `Etc/GMT+5`, are old ones or offsets with no
/// place, each the same as one of these.
const _regions = {'Africa', 'America', 'Antarctica', 'Arctic', 'Asia', 'Atlantic', 'Australia', 'Europe', 'Indian', 'Pacific'};

List<String>? _pickable;

/// The zones a traveller can pick, by city: one per city, and UTC. Where
/// an old name and a newer one name the same city, like
/// `America/Buenos_Aires` and `America/Argentina/Buenos_Aires`, the longer
/// is kept. Old names that are abbreviations, like `Australia/NSW`, are
/// left out.
List<String> pickableZones() {
  if (_pickable case final zones?) return zones;
  ensureTimeZones();
  final byCity = <String, String>{};
  for (final name in tz.timeZoneDatabase.locations.keys) {
    final parts = name.split('/');
    if (parts.length < 2 || !_regions.contains(parts.first)) continue;
    if (parts.last.length > 1 && parts.last == parts.last.toUpperCase()) continue;
    final city = zoneCity(name);
    final kept = byCity[city];
    final depth = kept?.split('/').length ?? 0;
    if (kept == null || parts.length > depth || (parts.length == depth && name.compareTo(kept) < 0)) byCity[city] = name;
  }
  final zones = [...byCity.values, if (zoneNamed('UTC') != null) 'UTC']
    ..sort((a, b) => zoneCity(a).toLowerCase().compareTo(zoneCity(b).toLowerCase()));
  return _pickable = List.unmodifiable(zones);
}

/// The phone's time zone by its IANA name, like `Europe/Paris`: read in
/// `main`, and again each time the app comes back to the foreground, since
/// the phone may have landed somewhere else since. Null where it can't be
/// told, and in tests that don't set one: times then read on the phone's
/// clock as Dart reads it, as they did before trips kept zones.
class PhoneZone extends Notifier<String?> {
  PhoneZone([this._initial]);

  final String? _initial;

  @override
  String? build() => _initial;

  /// Asks the phone again. A zone it can't tell leaves the one known.
  Future<void> refresh() async {
    final zone = await readPhoneZone();
    if (zone != null && ref.mounted) state = zone;
  }
}

final phoneZoneProvider = NotifierProvider<PhoneZone, String?>(PhoneZone.new);
