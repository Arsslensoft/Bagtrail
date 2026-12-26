import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/utils/trip_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../helpers/fixtures.dart';

// These cases have no TypeScript test; they hold what tripTime.ts does.
void main() {
  setUpAll(initializeDateFormatting);
  tearDown(() => Intl.defaultLocale = null);

  final now = DateTime(2026, 10, 15, 8);

  group('isTripPast', () {
    test('is past once the arrival, else the departure, has gone by', () {
      expect(isTripPast(makeTrip(change: (t) => t.copyWith(arrivalAt: '2026-10-14T08:00:00.000Z')), now), isTrue);
      expect(isTripPast(makeTrip(change: (t) => t.copyWith(departureAt: '2026-10-14T08:00:00.000Z')), now), isTrue);
      expect(
        isTripPast(
          makeTrip(
            change: (t) => t.copyWith(departureAt: '2026-10-14T08:00:00.000Z', arrivalAt: '2026-10-16T08:00:00.000Z'),
          ),
          now,
        ),
        isFalse,
      );
    });

    test('never counts an undated trip as past', () => expect(isTripPast(makeTrip(), now), isFalse));

    test('goes by a delayed departure when there is no arrival', () {
      final delayed = makeTrip(
        change: (t) => t.copyWith(departureAt: '2026-10-15T07:00:00.000Z', estimatedDepartureAt: '2026-10-15T09:00:00.000Z'),
      );
      expect(isTripPast(delayed, DateTime.utc(2026, 10, 15, 8)), isFalse);
      expect(isTripPast(delayed, DateTime.utc(2026, 10, 15, 9, 1)), isTrue);
    });
  });

  test('effectiveDeparture is the delayed time, else the scheduled one', () {
    final scheduled = makeTrip(change: (t) => t.copyWith(departureAt: '2026-10-14T08:00:00.000Z'));
    expect(effectiveDeparture(makeTrip()), isNull);
    expect(effectiveDeparture(scheduled), DateTime.utc(2026, 10, 14, 8));
    expect(effectiveDeparture(scheduled.copyWith(estimatedDepartureAt: '2026-10-14T09:15:00.000Z')), DateTime.utc(2026, 10, 14, 9, 15));
  });

  test('departureTime is null for a trip without a date', () {
    expect(departureTime(makeTrip()), isNull);
    expect(departureTime(makeTrip(change: (t) => t.copyWith(departureAt: '2026-10-14T08:00:00.000Z'))), DateTime.utc(2026, 10, 14, 8));
  });

  group('formatTripDate', () {
    test("shows the weekday, day and month, in the phone's locale", () {
      Intl.defaultLocale = 'en_GB';
      expect(formatTripDate('2026-10-15T10:00:00', now: now), 'Thu 15 Oct');
      Intl.defaultLocale = 'en_US';
      expect(formatTripDate('2026-10-15T10:00:00', now: now), 'Thu, Oct 15');
    });

    test('adds the year when it is not the current one', () {
      Intl.defaultLocale = 'en_GB';
      expect(formatTripDate('2027-01-02T10:00:00', now: now), 'Sat, 2 Jan 2027');
    });
  });

  group('formatClock', () {
    test("shows the hour in two digits, with the locale's clock", () {
      Intl.defaultLocale = 'en_GB';
      expect(formatClock('2026-10-15T08:40:00'), '08:40');
      Intl.defaultLocale = 'en_US';
      // CLDR puts a narrow no-break space before AM.
      expect(formatClock('2026-10-15T08:40:00'), '08:40\u202fAM');
    });

    test('leaves letters in quotes alone', () {
      Intl.defaultLocale = 'fr_CA';
      expect(formatClock('2026-10-15T08:40:00'), '08 h 40');
    });
  });

  // The traveller's example: in Paris, the flight back from Tokyo, leaving
  // at 10:30 Tokyo time, was typed in on the Tokyo clock and kept as the
  // moment it is, 01:30 UTC.
  group('a flight time in its own zone', () {
    const tokyo = '2026-11-02T01:30:00.000Z';
    setUp(() => Intl.defaultLocale = 'en_GB');

    test('reads 10:30 on the clocks of Tokyo, with the zone, on a phone in Paris', () {
      expect(formatClock(tokyo, zone: 'Asia/Tokyo', phone: 'Europe/Paris'), '10:30');
      expect(flightZoneHint(DateTime.parse(tokyo), zone: 'Asia/Tokyo', phone: 'Europe/Paris'), 'UTC+9');
      expect(formatFlightClock(tokyo, zone: 'Asia/Tokyo', phone: 'Europe/Paris'), '10:30 UTC+9');
    });

    test('reads 10:30 without the zone once the phone is in Tokyo', () {
      expect(formatFlightClock(tokyo, zone: 'Asia/Tokyo', phone: 'Asia/Tokyo'), '10:30');
      expect(flightClock(DateTime.parse(tokyo), zone: 'Asia/Tokyo', phone: 'Asia/Tokyo').hour, 10);
    });

    test('a trip without a zone reads on the phone’s clock, as before, with no zone shown', () {
      expect(formatFlightClock(tokyo, phone: 'Europe/Paris'), '02:30');
      expect(formatFlightClock(tokyo, phone: 'Asia/Tokyo'), '10:30');
      // Where the phone's zone isn't known, on its clock as Dart reads it.
      expect(formatFlightClock(isoString(DateTime(2026, 10, 15, 8, 40))), '08:40');
      expect(formatTripDate(isoString(DateTime(2026, 10, 15, 23, 30)), now: now), 'Thu 15 Oct');
    });

    test('so does one with a zone this phone does not know', () {
      expect(formatFlightClock(tokyo, zone: 'Mars/Olympus_Mons', phone: 'Europe/Paris'), '02:30');
      expect(flightZoneHint(DateTime.parse(tokyo), zone: 'Mars/Olympus_Mons', phone: 'Europe/Paris'), isNull);
    });

    test('shows no zone where the clocks read the same then', () {
      expect(formatFlightClock(tokyo, zone: 'Europe/Berlin', phone: 'Europe/Paris'), '02:30');
      // London and Lisbon change their clocks together.
      expect(flightZoneHint(DateTime.utc(2026, 7, 1, 9), zone: 'Europe/Lisbon', phone: 'Europe/London'), isNull);
    });

    test('names the offset at the flight’s date, summer time and all', () {
      expect(formatFlightClock('2026-07-01T08:30:00.000Z', zone: 'Europe/Paris', phone: 'America/New_York'), '10:30 UTC+2');
      expect(formatFlightClock('2026-12-01T09:30:00.000Z', zone: 'Europe/Paris', phone: 'America/New_York'), '10:30 UTC+1');
      // New York has gone to summer time on 8 March, Paris only on 29 March: 6 hours apart, not 5.
      expect(formatFlightClock('2026-03-15T09:30:00.000Z', zone: 'Europe/Paris', phone: 'America/New_York'), '10:30 UTC+1');
      expect(formatClock('2026-03-15T09:30:00.000Z', phone: 'America/New_York'), '05:30');
    });

    test('dates a late flight by its own clocks, though it is already the next day on the phone', () {
      // 22:30 in São Paulo on the 13th is 03:30 on the 14th in Paris.
      const late = '2026-10-14T01:30:00.000Z';
      expect(formatTripDate(late, now: now, zone: 'America/Sao_Paulo', phone: 'Europe/Paris'), 'Tue 13 Oct');
      expect(formatTripDate(late, now: now, phone: 'Europe/Paris'), 'Wed 14 Oct');
    });
  });

  group('flightDate', () {
    test("dates a flight on its own airport's clock", () {
      // 22:30 in São Paulo on the 13th, already the 14th in Paris and in UTC.
      expect(flightDate('2026-10-14T01:30:00.000Z', zone: 'America/Sao_Paulo', phone: 'Europe/Paris'), '2026-10-13');
      expect(flightDate('2026-10-14T01:30:00.000Z', phone: 'Europe/Paris'), '2026-10-14');
    });

    test("dates a trip without a zone on the phone's clock, as before, not in UTC", () {
      expect(flightDate(isoString(DateTime(2026, 10, 13, 22, 30))), '2026-10-13');
      expect(flightDate(isoString(DateTime(2026, 10, 13, 0, 30))), '2026-10-13');
      // A time without a zone is already the phone's.
      expect(flightDate('2026-10-13T23:59'), '2026-10-13');
    });

    test('is null without a date', () {
      expect(flightDate(null), isNull);
      expect(flightDate('soon'), isNull);
    });
  });

  group('formatDuration', () {
    test('gives hours and minutes between departure and arrival', () {
      expect(formatDuration('2026-10-15T08:00:00Z', '2026-10-15T10:25:00Z'), '2h 25m');
      expect(formatDuration('2026-10-15T08:00:00Z', '2026-10-15T08:45:00Z'), '45m');
    });

    test('gives nothing when a time is missing or they are out of order', () {
      expect(formatDuration(null, '2026-10-15T10:25:00Z'), isNull);
      expect(formatDuration('2026-10-15T10:25:00Z', '2026-10-15T08:00:00Z'), isNull);
    });
  });

  test('formatTimeUntil counts days, hours and minutes', () {
    expect(formatTimeUntil(const Duration(days: 2, hours: 13, minutes: 5)), '2d 13h');
    expect(formatTimeUntil(const Duration(hours: 4, minutes: 5)), '4h 05m');
    expect(formatTimeUntil(const Duration(minutes: 12, seconds: 59)), '12m');
    expect(formatTimeUntil(const Duration(minutes: -3)), '0m');
  });
}
