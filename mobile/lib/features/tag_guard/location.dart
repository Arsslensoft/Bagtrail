import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/time.dart';
import '../../utils/airports.dart';
import 'checks.dart' show AirportDistance;
import 'events.dart' show jsNumberString;
import 'models.dart';

/// A position as the phone reports it.
typedef RawPosition = ({double latitude, double longitude, double accuracy, DateTime timestamp});

/// Reads the phone's position, or null when location is off or refused. Tests replace it.
typedef PositionReader = Future<RawPosition?> Function(Duration timeout);

/// A fix is worth attaching to a photo while it is this fresh.
const fixFresh = Duration(minutes: 5);

/// A fix from the last minute is as good as a new one, and comes at once.
const _maximumAge = Duration(minutes: 1);

/// `Math.round`: halves go up, also below zero.
double _round(double value) => (value + 0.5).floorToDouble();

/// Whether [fix] is recent enough to attach to a photo.
bool isFresh(GeoFix? fix, {DateTime? now}) {
  final at = parseIso(fix?.at);
  return at != null && (now ?? DateTime.now()).difference(at) <= fixFresh;
}

/// Great-circle distance in kilometres.
double distanceKm(({double lat, double lon}) a, ({double lat, double lon}) b) {
  double rad(double deg) => deg * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * 6371 * math.asin(math.min(1, math.sqrt(h)));
}

/// A link that opens the spot on OpenStreetMap, for the report.
String mapLink(GeoFix fix) {
  final (lat, lon) = (jsNumberString(fix.lat), jsNumberString(fix.lon));
  return 'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=17/$lat/$lon';
}

/// Where the phone is, and where airports are.
class GuardLocator {
  GuardLocator({required this.airports, PositionReader? readPosition}) : _readPosition = readPosition ?? _readWithGeolocator;

  /// Reads the airport table shipped with the app.
  final Future<AirportTable> Function() airports;
  final PositionReader _readPosition;

  /// Where the phone is now, or null when location is off, refused or too slow.
  Future<GeoFix?> getCurrentFix({Duration timeout = const Duration(seconds: 15)}) async {
    try {
      final position = await _readPosition(timeout);
      if (position == null) return null;
      return GeoFix(
        lat: _round(position.latitude * 1e5) / 1e5,
        lon: _round(position.longitude * 1e5) / 1e5,
        accuracyM: _round(position.accuracy),
        at: isoString(position.timestamp),
      );
    } on Object catch (err) {
      debugPrint('No location: $err');
      return null;
    }
  }

  /// How far a fix was from an airport, or null when the airport's position is unknown.
  Future<AirportDistance?> airportDistance(GeoFix fix, String? code) async {
    if (code == null || code.isEmpty) return null;
    final airport = (await airports()).position(code);
    return airport == null ? null : AirportDistance(code: code.toUpperCase(), km: distanceKm((lat: fix.lat, lon: fix.lon), airport));
  }
}

/// The phone's position from its location service, asking for permission
/// first when the traveller hasn't been asked yet, as the browser did.
Future<RawPosition?> _readWithGeolocator(Duration timeout) async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) return null;

  final last = await Geolocator.getLastKnownPosition();
  final position = last != null && DateTime.now().difference(last.timestamp) <= _maximumAge
      ? last
      : await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeout),
        );
  return (latitude: position.latitude, longitude: position.longitude, accuracy: position.accuracy, timestamp: position.timestamp);
}

final guardLocatorProvider = Provider<GuardLocator>((ref) => GuardLocator(airports: () => ref.read(airportTableProvider.future)));
