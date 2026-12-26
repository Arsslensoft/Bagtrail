import 'package:bagtrail/features/trips/flight_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../../helpers/fixtures.dart';

void main() {
  setUpAll(initializeDateFormatting);
  setUp(() => Intl.defaultLocale = 'en_GB');
  tearDown(() => Intl.defaultLocale = null);

  group('flightUpdateSummary', () {
    // Leaving Tokyo at 10:30, Tokyo time, delayed to 11:10.
    final delayed = makeTrip(
      change: (t) => t.copyWith(
        gate: 'K32',
        departureAt: '2026-11-02T01:30:00.000Z',
        estimatedDepartureAt: '2026-11-02T02:10:00.000Z',
        departureZone: 'Asia/Tokyo',
      ),
    );

    test("tells the delay on the departure airport's clock, with its zone where the phone's reads differently", () {
      expect(flightUpdateSummary(delayed, phone: 'Europe/Paris'), 'Gate K32 · Delayed to 11:10 UTC+9');
      expect(flightUpdateSummary(delayed, phone: 'Asia/Tokyo'), 'Gate K32 · Delayed to 11:10');
    });

    test("tells it on the phone's clock for a trip without a zone, as before", () {
      expect(flightUpdateSummary(delayed.copyWith(departureZone: null), phone: 'Europe/Paris'), 'Gate K32 · Delayed to 03:10');
    });

    test('is null when nothing was typed in', () => expect(flightUpdateSummary(makeTrip()), isNull));
  });
}
