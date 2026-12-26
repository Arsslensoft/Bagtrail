import 'dart:convert';

import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/location.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/features/tag_guard/wizard/guard_trip.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fixtures.dart';
import '../../../helpers/test_app.dart';

final position = (latitude: -26.1392, longitude: 28.346, accuracy: 20.0, timestamp: DateTime.utc(2026, 10, 15, 7, 59));

void main() {
  late ProviderContainer container;
  late List<RawPosition?> positions;

  setUp(() {
    positions = [position];
    final locator = GuardLocator(
      airports: () async => AirportTable.parse('JNB|ZA|-26.1392|28.2460|Johannesburg|OR Tambo International Airport\n'),
      readPosition: (_) async => positions.isEmpty ? null : positions.removeAt(0),
    );
    container = ProviderContainer(overrides: [...testOverrides(), guardLocatorProvider.overrideWithValue(locator)]);
    addTearDown(container.dispose);
    container.read(tripsRepositoryProvider)
      ..saveTrips([makeTrip(change: (trip) => trip.copyWith(fromAirportCode: 'jnb'))])
      ..saveLuggages([makeLuggage(id: 'bag-1'), makeLuggage(id: 'bag-2', tripId: 'other')]);
  });

  /// Lets the lookups finish.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('guardTripProvider', () {
    test('gives the trip, its bags and its record, and follows changes', () {
      final first = container.read(guardTripProvider('trip-1'));
      expect(first.trip?.id, 'trip-1');
      expect([for (final bag in first.luggages) bag.id], ['bag-1']);
      expect(first.record.bags, isEmpty);

      container.read(guardStoreProvider).selectBags('trip-1', ['bag-1']);
      expect(container.read(guardTripProvider('trip-1')).record.selected, ['bag-1']);
      expect(container.read(guardTripProvider('gone')).trip, isNull);
    });
  });

  group('deskFixToKeep', () {
    final now = DateTime.utc(2026, 10, 15, 8);
    GeoFix fixAt(String at) => GeoFix(lat: -26.1392, lon: 28.246, accuracyM: 20, at: at);
    final fresh = fixAt('2026-10-15T07:58:00.000Z');
    final stale = fixAt('2026-10-15T06:00:00.000Z');
    GuardRecord saved(GeoFix? location, {List<Seal> seals = const []}) => GuardRecord(
      tripId: 'trip-1',
      desk: DeskInfo(location: location),
      seals: seals,
      updatedAt: '',
    );

    test('takes a fix found in the last few minutes', () {
      expect(deskFixToKeep(saved(null), fresh, now: now), fresh);
      expect(deskFixToKeep(saved(stale), fresh, now: now), fresh);
    });

    test('leaves out an older fix, and clears an older one saved before', () {
      expect(deskFixToKeep(saved(null), stale, now: now), isNull);
      expect(deskFixToKeep(saved(fixAt('2026-10-14T19:00:00.000Z')), null, now: now), isNull);
      expect(deskFixToKeep(saved(fixAt('2026-10-14T19:00:00.000Z')), stale, now: now), isNull);
    });

    test('keeps a fix saved while it was fresh, or one a seal made at the desk holds', () {
      expect(deskFixToKeep(saved(stale), stale, now: now), stale);
      expect(deskFixToKeep(saved(fresh), null, now: now), fresh);

      Seal sealed(String manifest) => Seal(version: 1, sealedAt: '', manifest: manifest, sha256: '');
      final atDesk = sealed(
        jsonEncode({
          'desk': {'location': stale.toJson()},
        }),
      );
      expect(deskFixToKeep(saved(stale, seals: [atDesk]), null, now: now), stale);
      final atHome = sealed(
        jsonEncode({
          'stage': 'home',
          'desk': {'location': stale.toJson()},
        }),
      );
      expect(deskFixToKeep(saved(stale, seals: [atHome, sealed('not json')]), null, now: now), isNull);
    });
  });

  group('deskLocationProvider', () {
    test('finds the phone, then how far it is from the departure airport', () async {
      final states = <LocationState>[];
      container.listen(deskLocationProvider('trip-1'), (_, next) => states.add(next), fireImmediately: true);

      await settle();

      expect(states.first, isA<Locating>());
      expect(states.whereType<LocationFound>().first.distance, isNull);
      final found = container.read(deskLocationProvider('trip-1')) as LocationFound;
      expect(found.fix, isA<GeoFix>().having((fix) => fix.lat, 'lat', -26.1392));
      expect(found.distance?.code, 'JNB');
      expect(found.distance?.km, closeTo(10, 0.5));
    });

    test('says when location is off, and looks again on retry', () async {
      positions = [null, position];
      container.listen(deskLocationProvider('trip-1'), (_, _) {}, fireImmediately: true);
      await settle();
      expect(container.read(deskLocationProvider('trip-1')), isA<LocationOff>());

      container.read(deskLocationProvider('trip-1').notifier).retry();
      expect(container.read(deskLocationProvider('trip-1')), isA<Locating>());
      await settle();
      expect(container.read(deskLocationProvider('trip-1')).fix, isNotNull);
    });
  });
}
