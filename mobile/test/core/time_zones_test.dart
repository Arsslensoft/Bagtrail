import 'package:bagtrail/core/time_zones.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('zoneNamed', () {
    test('finds zones by their IANA names, old ones too', () {
      expect(zoneNamed('Asia/Tokyo')?.name, 'Asia/Tokyo');
      expect(zoneNamed('Asia/Calcutta'), isNotNull);
    });

    test('is null without a name, or for one the database does not know', () {
      expect(zoneNamed(null), isNull);
      expect(zoneNamed(''), isNull);
      expect(zoneNamed('Mars/Olympus_Mons'), isNull);
    });
  });

  group('instantAt and clockIn', () {
    test('10:30 on the clocks of Tokyo is 01:30 UTC, and reads back as 10:30 there', () {
      final instant = instantAt(DateTime(2026, 11, 2, 10, 30), 'Asia/Tokyo');
      expect(instant.toUtc(), DateTime.utc(2026, 11, 2, 1, 30));
      final there = clockIn(instant, 'Asia/Tokyo');
      expect((there.day, there.hour, there.minute), (2, 10, 30));
      // On the clocks of Paris, the same moment is still the night before.
      final paris = clockIn(instant, 'Europe/Paris');
      expect((paris.day, paris.hour, paris.minute), (2, 2, 30));
    });

    test('follows summer time where the zone has it', () {
      expect(instantAt(DateTime(2026, 7, 1, 10, 30), 'Europe/Paris').toUtc(), DateTime.utc(2026, 7, 1, 8, 30));
      expect(instantAt(DateTime(2026, 12, 1, 10, 30), 'Europe/Paris').toUtc(), DateTime.utc(2026, 12, 1, 9, 30));
      expect(instantAt(DateTime(2026, 7, 1, 10, 30), 'America/Sao_Paulo').toUtc(), DateTime.utc(2026, 7, 1, 13, 30));
    });

    test('takes a time the clocks skip as the same time after the change, and one they repeat as the second', () {
      // Paris goes from 02:00 to 03:00 on 29 March 2026, and from 03:00 back to 02:00 on 25 October.
      expect(instantAt(DateTime(2026, 3, 29, 2, 30), 'Europe/Paris').toUtc(), DateTime.utc(2026, 3, 29, 1, 30));
      expect(instantAt(DateTime(2026, 10, 25, 2, 30), 'Europe/Paris').toUtc(), DateTime.utc(2026, 10, 25, 1, 30));
    });

    test('goes by the phone without a zone, or with one it does not know', () {
      final wall = DateTime(2026, 11, 2, 10, 30);
      expect(instantAt(wall, null), wall);
      expect(instantAt(wall, 'Mars/Olympus_Mons'), wall);
      final instant = DateTime.utc(2026, 11, 2, 1, 30);
      expect(clockIn(instant, null), instant.toLocal());
    });
  });

  test('offsetAt is how far ahead of UTC the clocks are then', () {
    expect(offsetAt(DateTime.utc(2026, 7, 1), 'Europe/Paris'), const Duration(hours: 2));
    expect(offsetAt(DateTime.utc(2026, 12, 1), 'Europe/Paris'), const Duration(hours: 1));
    expect(offsetAt(DateTime.utc(2026, 12, 1), 'Asia/Kolkata'), const Duration(hours: 5, minutes: 30));
    expect(offsetAt(DateTime.utc(2026, 12, 1), null), DateTime.utc(2026, 12, 1).toLocal().timeZoneOffset);
  });

  test('utcOffsetLabel writes the offset as travellers read it', () {
    expect(utcOffsetLabel(const Duration(hours: 9)), 'UTC+9');
    expect(utcOffsetLabel(const Duration(hours: -3)), 'UTC-3');
    expect(utcOffsetLabel(const Duration(hours: 5, minutes: 30)), 'UTC+5:30');
    expect(utcOffsetLabel(const Duration(hours: -9, minutes: -30)), 'UTC-9:30');
    expect(utcOffsetLabel(Duration.zero), 'UTC');
  });

  test('zoneCity and zoneRegion name a zone in words', () {
    expect((zoneCity('Asia/Tokyo'), zoneRegion('Asia/Tokyo')), ('Tokyo', 'Asia'));
    expect(
      (zoneCity('America/Argentina/Buenos_Aires'), zoneRegion('America/Argentina/Buenos_Aires')),
      ('Buenos Aires', 'America · Argentina'),
    );
    expect((zoneCity('UTC'), zoneRegion('UTC')), ('UTC', ''));
  });

  group('pickableZones', () {
    test('has the cities, and UTC, in order of their names', () {
      final zones = pickableZones();
      expect(zones, containsAll(['Asia/Tokyo', 'Europe/Paris', 'Europe/Amsterdam', 'America/Argentina/Buenos_Aires', 'UTC']));
      final cities = [for (final zone in zones) zoneCity(zone).toLowerCase()];
      expect(cities, [...cities]..sort());
    });

    test('names each city once, and leaves out the old names that are not places', () {
      final zones = pickableZones();
      expect(zones, isNot(anyOf(contains('America/Buenos_Aires'), contains('US/Pacific'), contains('Etc/GMT+5'))));
      expect(zones, isNot(anyOf(contains('Australia/NSW'), contains('Australia/ACT'))));
      final cities = [for (final zone in zones) zoneCity(zone)];
      expect(cities.toSet(), hasLength(cities.length));
    });
  });

  group('phoneZoneProvider', () {
    test('is unknown until the phone tells it, so times read on the phone’s clock', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(phoneZoneProvider), isNull);
    });

    test('holds the zone it starts with, which tests set', () {
      final container = ProviderContainer(overrides: [phoneZoneProvider.overrideWith(() => PhoneZone('Europe/Paris'))]);
      addTearDown(container.dispose);
      expect(container.read(phoneZoneProvider), 'Europe/Paris');
    });
  });
}
