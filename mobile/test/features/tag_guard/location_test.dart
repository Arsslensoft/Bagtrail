import 'dart:async';

import 'package:bagtrail/features/tag_guard/location.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final airports = AirportTable.parse('JNB|ZA|-26.1392|28.2460|Johannesburg|OR Tambo International Airport\n');

  GuardLocator locatorWith({PositionReader? readPosition}) => GuardLocator(airports: () async => airports, readPosition: readPosition);

  group('distanceKm', () {
    test('measures great-circle distances', () {
      // Johannesburg to Frankfurt is about 8,660 km.
      expect(distanceKm((lat: -26.1392, lon: 28.246), (lat: 50.0333, lon: 8.5706)), closeTo(8660, 50));
      expect(distanceKm((lat: 1, lon: 1), (lat: 1, lon: 1)), 0);
    });
  });

  group('isFresh', () {
    test('accepts a fix up to five minutes old', () {
      final now = DateTime.utc(2026, 10, 13, 8, 10);
      expect(isFresh(const GeoFix(lat: 0, lon: 0, accuracyM: 5, at: '2026-10-13T08:06:00Z'), now: now), isTrue);
      expect(isFresh(const GeoFix(lat: 0, lon: 0, accuracyM: 5, at: '2026-10-13T08:04:00Z'), now: now), isFalse);
      expect(isFresh(null, now: now), isFalse);
    });
  });

  group('whileInFront', () {
    const limit = Duration(seconds: 15);

    testWidgets('gives up once the limit has passed', (tester) async {
      Object? error;
      unawaited(whileInFront(Completer<int>().future, limit).then((_) {}, onError: (Object err) => error = err));

      await tester.pump(const Duration(seconds: 14));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
    });

    testWidgets('does not count the time a prompt is over the app', (tester) async {
      final answer = Completer<int>();
      int? found;
      unawaited(whileInFront(answer.future, limit).then((value) => found = value));

      await tester.pump(const Duration(seconds: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 60));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 14));
      answer.complete(7);
      await tester.pump();

      expect(found, 7);
    });

    testWidgets('gives up after the prompt too', (tester) async {
      Object? error;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      unawaited(whileInFront(Completer<int>().future, limit).then((_) {}, onError: (Object err) => error = err));

      await tester.pump(const Duration(seconds: 60));
      expect(error, isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 16));
      expect(error, isA<TimeoutException>());
    });
  });

  group('getCurrentFix', () {
    test('rounds the position and keeps its accuracy and time', () async {
      final located = locatorWith(
        readPosition: (_) async => (latitude: -26.139211, longitude: 28.2460049, accuracy: 23.7, timestamp: DateTime.utc(2026, 10, 13, 8)),
      );
      final fix = await located.getCurrentFix();
      expect(fix?.toJson(), {'lat': -26.13921, 'lon': 28.246, 'accuracyM': 24, 'at': '2026-10-13T08:00:00.000Z'});
    });

    test('gives null when location is refused or missing', () async {
      expect(await locatorWith(readPosition: (_) async => throw Exception('denied')).getCurrentFix(), isNull);
      expect(await locatorWith(readPosition: (_) async => null).getCurrentFix(), isNull);
    });

    test('waits only as long as asked', () async {
      Duration? asked;
      await locatorWith(
        readPosition: (timeout) async {
          asked = timeout;
          return null;
        },
      ).getCurrentFix(timeout: const Duration(seconds: 3));
      expect(asked, const Duration(seconds: 3));
    });
  });

  group('airportDistance', () {
    test('measures from the fix to the departure airport', () async {
      const fix = GeoFix(lat: -26.1392, lon: 28.346, accuracyM: 20, at: '2026-10-13T08:00:00Z');
      final locator = locatorWith();
      final distance = await locator.airportDistance(fix, 'jnb');
      expect(distance?.code, 'JNB');
      expect(distance?.km, closeTo(10, 0.5));
      expect(await locator.airportDistance(fix, null), isNull);
      expect(await locator.airportDistance(fix, 'XXX'), isNull);
    });
  });

  test('links a fix to OpenStreetMap', () {
    expect(
      mapLink(const GeoFix(lat: 1.5, lon: -2.25, accuracyM: 1, at: '')),
      'https://www.openstreetmap.org/?mlat=1.5&mlon=-2.25#map=17/1.5/-2.25',
    );
    expect(mapLink(const GeoFix(lat: 28, lon: -2, accuracyM: 1, at: '')), 'https://www.openstreetmap.org/?mlat=28&mlon=-2#map=17/28/-2');
  });
}
