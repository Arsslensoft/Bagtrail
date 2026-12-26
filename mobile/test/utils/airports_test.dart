import 'package:bagtrail/utils/airports.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAirportCode', () {
    test('finds airports in the built-in table, ignoring case and whitespace', () {
      expect(resolveAirportCode(' jfk '), const AirportInfo(code: 'JFK', city: 'New York', name: 'John F. Kennedy Intl', country: 'US'));
    });

    test('returns null for unknown or empty codes', () {
      expect(resolveAirportCode('ZZZ'), isNull);
      expect(resolveAirportCode('  '), isNull);
    });
  });

  group('formatAirportShort', () {
    test('adds the city for known airports', () => expect(formatAirportShort('lhr'), 'LHR - London'));

    test('falls back to the bare code', () {
      expect(formatAirportShort('zzz'), 'ZZZ');
      expect(formatAirportShort(''), '');
    });
  });

  group('the airport table', () {
    late AirportTable table;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      table = await container.read(airportTableProvider.future);
    });

    test('holds the airports with flights, with their country and place', () {
      expect(table.length, greaterThan(4000));
      expect(table['kef'], const AirportInfo(code: 'KEF', city: 'Reykjavik', name: 'Keflavik', country: 'IS'));
      expect(table['DJE']?.countryCode, 'TN');
      expect(table.position('jnb')!.lat, closeTo(-26.1392, 0.01));
      expect(table.position('jnb')!.lon, closeTo(28.246, 0.01));
    });

    test('knows a city by its code, which has no one place', () {
      expect(table['PAR']?.name, 'All Paris Airports');
      expect(table.position('PAR'), isNull);
    });

    test('has nothing for a code no airport has', () {
      for (final code in ['ZZZ', '', 'J1', 'TOOLONG']) {
        expect(table[code], isNull, reason: code);
        expect(table.position(code), isNull, reason: code);
      }
    });

    test('every airport is a place on Earth in a country', () {
      for (final code in table.codes) {
        final at = table.position(code)!;
        expect(at.lat.abs() <= 90 && at.lon.abs() <= 180, isTrue, reason: code);
        expect(table[code]!.countryCode, matches(RegExp(r'^[A-Z]{2}$')), reason: code);
        expect(table[code]!.city, isNotEmpty, reason: code);
      }
    });
  });

  test('airportInfoProvider finds airports, and null for an unknown code', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect((await container.read(airportInfoProvider('lhr').future))?.city, 'London');
    expect((await container.read(airportInfoProvider('dje').future))?.countryCode, 'TN');
    expect(await container.read(airportInfoProvider('zzz').future), isNull);
  });
}
