import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/utils/boarding_pass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../helpers/fixtures.dart';

void main() {
  setUpAll(initializeDateFormatting);

  group('parseBoardingPass', () {
    test('reads every mandatory field of the IATA sample pass', () {
      final pass = parseBoardingPass(iataSampleBoardingPass)!;
      expect(pass.raw, iataSampleBoardingPass);
      expect(pass.legs, 1);
      expect(pass.passengerName, 'DESMARAIS/LUC');
      expect(pass.lastName, 'DESMARAIS');
      expect(pass.firstName, 'LUC');
      expect(pass.pnr, 'ABC123');
      expect(pass.fromAirport, 'YUL');
      expect(pass.toAirport, 'FRA');
      expect(pass.carrier, 'AC');
      expect(pass.flightNumber, '834');
      expect(pass.flight, 'AC834');
      expect(pass.julianDate, '226');
      expect(pass.compartment, 'F');
      expect(pass.compartmentLabel, 'First Class');
      expect(pass.seat, '1A');
      expect(pass.sequenceNumber, '25');
    });

    test('keeps only the first given name when a title or middle name follows', () {
      final pass = parseBoardingPass(buildBoardingPass(name: 'SMITH/JOHN MR'));
      expect(pass?.lastName, 'SMITH');
      expect(pass?.firstName, 'JOHN');
    });

    test('handles three-letter carriers and flight numbers with an operational suffix', () {
      final pass = parseBoardingPass(buildBoardingPass(carrier: 'EZY', flight: '0012A'));
      expect(pass?.carrier, 'EZY');
      expect(pass?.flight, 'EZY12');
    });

    for (final (compartment, label) in [('Y', 'Economy'), ('W', 'Premium Economy'), ('J', 'Business'), ('y', 'Economy')]) {
      test('labels compartment $compartment as $label', () {
        expect(parseBoardingPass(buildBoardingPass(compartment: compartment))?.compartmentLabel, label);
      });
    }

    test('turns the day-of-year into a month and day', () {
      expect(parseBoardingPass(buildBoardingPass(julian: '045'))?.date, 'Feb 14');
      expect(parseBoardingPass(buildBoardingPass(julian: '366'))?.date, 'Dec 31');
    });

    test('reads the day in a leap year, as the Capacitor app did, because sealed records hash it', () {
      // Day 226 is Aug 14 in 2026, but Aug 13 in 2000; seal manifests hold this text.
      expect(parseBoardingPass(buildBoardingPass(julian: '226'))?.date, 'Aug 13');
    });

    test('shows the raw value when the day-of-year is out of range', () {
      expect(parseBoardingPass(buildBoardingPass(julian: '000'))?.date, '000');
    });

    for (final (label, raw) in [
      ('an empty string', ''),
      ('a product barcode', '3017620422003'),
      ('a string not starting with M', 'X${iataSampleBoardingPass.substring(1)}'),
      ('a truncated pass', iataSampleBoardingPass.substring(0, 59)),
      ('zero legs', buildBoardingPass(legs: '0')),
      ('a non-numeric leg count', buildBoardingPass(legs: 'X')),
    ]) {
      test('returns null for $label', () => expect(parseBoardingPass(raw), isNull));
    }
  });

  group('dayLabel', () {
    test('reads the day in the year nearest now, unlike the sealed date', () {
      final pass = parseBoardingPass(buildBoardingPass(julian: '078'))!;
      expect(pass.date, 'Mar 18');
      expect(pass.dayLabel(now: DateTime(2026, 3, 10)), 'Mar 19');
      expect(pass.dayLabel(now: DateTime(2028, 3, 10)), 'Mar 18');
    });

    test('falls back to the date when the barcode names no day', () {
      expect(parseBoardingPass(buildBoardingPass(julian: '000'))!.dayLabel(now: DateTime(2026, 3, 10)), '000');
      expect(parseBoardingPass(buildBoardingPass(julian: '366'))!.dayLabel(now: DateTime(2026, 6, 1)), 'Dec 31');
    });
  });

  group('guessBoardingPassDateTime', () {
    DateTime? guess(String julian, DateTime now) {
      final iso = guessBoardingPassDateTime(julian, now: now);
      return iso == null ? null : DateTime.parse(iso).toLocal();
    }

    test('places the day-of-year at the given local time', () {
      final guess = DateTime.parse(guessBoardingPassDateTime('060', hour: 14, minute: 30, now: DateTime(2026, 2, 12))!).toLocal();
      expect(guess.year, 2026);
      expect(guess.month, 3); // March: 2026 is not a leap year
      expect(guess.day, 1);
      expect(guess.hour, 14);
      expect(guess.minute, 30);
    });

    test('picks the year that puts the day nearest now, before or after it', () {
      expect(guess('003', DateTime(2026, 12, 28)), DateTime(2027, 1, 3, 12));
      expect(guess('360', DateTime(2027, 1, 2)), DateTime(2026, 12, 26, 12));
      expect(guess('226', DateTime(2026, 10, 15)), DateTime(2026, 8, 14, 12));
      expect(guess('060', DateTime(2026, 10, 12)), DateTime(2027, 3, 1, 12));
    });

    test('reads day 366 only in a leap year', () {
      expect(guess('366', DateTime(2024, 12, 30)), DateTime(2024, 12, 31, 12));
      expect(guess('366', DateTime(2027, 6, 1)), DateTime(2028, 12, 31, 12));
      expect(guess('366', DateTime(2026, 6, 1)), isNull);
    });

    test("places it on the clocks of the departure's zone", () {
      // Day 306 of 2026 is 2 November: noon in Tokyo is 03:00 UTC, in Paris 11:00.
      expect(guessBoardingPassDateTime('306', now: DateTime(2026, 10, 28), zone: 'Asia/Tokyo'), '2026-11-02T03:00:00.000Z');
      expect(guessBoardingPassDateTime('306', now: DateTime(2026, 10, 28), zone: 'Europe/Paris'), '2026-11-02T11:00:00.000Z');
      // Without one, on the phone's, as before.
      expect(guessBoardingPassDateTime('306', now: DateTime(2026, 10, 28)), isoString(DateTime(2026, 11, 2, 12)));
    });

    test('defaults to noon', () {
      final guess = DateTime.parse(guessBoardingPassDateTime('100')!).toLocal();
      expect(guess.hour, 12);
      expect(guess.minute, 0);
    });

    for (final julian in ['000', '367', 'abc', '']) {
      test('returns null for day "$julian"', () => expect(guessBoardingPassDateTime(julian), isNull));
    }
  });
}
