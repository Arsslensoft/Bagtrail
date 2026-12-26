import 'dart:io';

import 'package:bagtrail/utils/airports.dart';
import 'package:bagtrail/utils/climate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('monthsOfStay', () {
    test('has the months the stay is in, in order, over the new year too', () {
      expect(monthsOfStay('2026-11-02', 7), [11]);
      expect(monthsOfStay('2026-12-20', 25), [12, 1]);
      expect(monthsOfStay('2026-06-10', 90), [6, 7, 8, 9]);
    });

    test('leaves out a month it only touches', () {
      expect(monthsOfStay('2026-10-30', 10), [11]);
      expect(monthsOfStay('2026-10-31', 1), [10, 11]);
    });

    test('has none without a date', () {
      expect(monthsOfStay(null, 7), isEmpty);
      expect(monthsOfStay('soon', 7), isEmpty);
    });
  });

  group('the weather table shipped with the app', () {
    late ClimateTable table;
    late AirportTable airports;

    setUpAll(() {
      table = ClimateTable.parse(File('assets/climate.txt').readAsStringSync());
      airports = AirportTable.parse(File('assets/airports.txt').readAsStringSync());
    });

    test('holds nearly every airport', () {
      expect(table.length, greaterThan(airports.length * 0.99));
      for (final code in ['CDG', 'TUN', 'JFK', 'SIN', 'GRU', 'SYD', 'NYC', 'TYO']) {
        expect(table.at(code, [1]), isNotNull, reason: code);
      }
    });

    // What each city's weather service gives as its usual lows and highs.
    for (final (code, month, low, high) in [
      ('CDG', 7, 15, 25),
      ('TUN', 8, 22, 33),
      ('LIS', 11, 11, 18),
      ('DXB', 8, 31, 41),
      ('KEF', 1, -2, 3),
      ('BKK', 4, 27, 35),
      ('JFK', 1, -3, 4),
      ('SYD', 1, 20, 27),
      ('NBO', 7, 12, 22),
      ('SVO', 1, -9, -4),
    ]) {
      test('is close to the usual weather at $code in month $month', () {
        final weather = table.at(code, [month])!;
        expect(weather.lowC, closeTo(low, 5));
        expect(weather.highC, closeTo(high, 5));
      });
    }

    test('knows the wet months from the dry ones', () {
      expect(table.at('BOM', [7])!.rainMm, greaterThan(200));
      expect(table.at('BOM', [2])!.rainMm, lessThan(15));
      expect(table.at('CAI', [7])!.rainMm, lessThan(5));
    });

    test('spans the coldest nights and warmest days of several months', () {
      final june = table.at('CDG', [6])!;
      final january = table.at('CDG', [1])!;
      final both = table.at('CDG', [1, 6])!;
      expect((both.lowC, both.highC), (january.lowC, june.highC));
    });

    test('has nothing for an unknown airport or no month', () {
      expect(table.at('ZZZ', [1]), isNull);
      expect(table.at('', [1]), isNull);
      expect(table.at('CDG', []), isNull);
    });
  });
}
