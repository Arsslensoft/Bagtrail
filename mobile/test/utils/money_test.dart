import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../helpers/fixtures.dart';

void main() {
  setUpAll(initializeDateFormatting);

  group('currencyForLocale', () {
    for (final (locale, currency) in [
      ('en-US', 'USD'),
      ('en-GB', 'GBP'),
      ('de-DE', 'EUR'),
      ('fr-TN', 'TND'),
      ('fr_TN', 'TND'),
      ('ja', 'JPY'),
      ('fr', 'EUR'),
      ('xx-QQ', 'EUR'),
      ('not a locale', 'EUR'),
    ]) {
      test('$locale → $currency', () => expect(currencyForLocale(locale), currency));
    }
  });

  group('defaultCurrency', () {
    test('prefers the currency the traveller used last', () {
      Product dated(String id, String addedAt, [String? currency]) => makeProduct(
        id: id,
        change: (p) => p.copyWith(addedAt: addedAt, currency: currency),
      );
      final luggages = [
        makeLuggage(
          products: [
            dated('a', '2026-01-01T00:00:00Z', 'GBP'),
            dated('b', '2026-03-01T00:00:00Z', 'CHF'),
            dated('c', '2026-05-01T00:00:00Z'),
          ],
        ),
      ];
      expect(defaultCurrency(luggages, locale: 'en-US'), 'CHF');
    });

    test('falls back to the region of the phone', () => expect(defaultCurrency([], locale: 'en-AU'), 'AUD'));
  });

  group('currencyDecimals', () {
    test("counts the decimals of each currency, and two for a code intl doesn't know", () {
      expect(
        [
          for (final code in ['EUR', 'usd', 'JPY', 'KRW', 'TND', 'KWD', 'XYZ', 'eur!', null]) currencyDecimals(code),
        ],
        [2, 2, 0, 0, 3, 3, 2, 2, 2],
      );
    });
  });

  group('parseAmount', () {
    for (final (text, amount) in [
      ('49.90', 49.9),
      ('49,9', 49.9),
      (' 1 200 ', 1200.0),
      ('0', 0.0),
      ('3.14159', 3.14),
      ('0,500', 0.5),
      ('1234,567', 1234.57),
      ('1.240,50', 1240.5),
      ('1,240.50', 1240.5),
      ('1 240,50', 1240.5),
      ('1,240,500', 1240500.0),
      ('1.240.500', 1240500.0),
      ('12.345.678,9', 12345678.9),
      ('.5', 0.5),
    ]) {
      test('reads "$text" as $amount', () => expect(parseAmount(text, currency: 'EUR'), amount));
    }

    test('refuses a lone separator before three digits in a currency with two decimals, which could be either', () {
      for (final text in ['1,240', '1.240', '12,345', '999.999']) {
        expect(parseAmount(text, currency: 'EUR'), isNaN, reason: text);
      }
      expect(parseAmount('1,240'), isNaN);
    });

    test('reads it by what the currency counts in after the point', () {
      expect(parseAmount('12.345', currency: 'TND'), 12.345);
      expect(parseAmount('12,345', currency: 'TND'), 12.345);
      expect(parseAmount('1,240', currency: 'JPY'), 1240.0);
      expect(parseAmount('1.240', currency: 'JPY'), 1240.0);
    });

    test("rounds to the currency's own decimals", () {
      expect(parseAmount('12.3456', currency: 'TND'), 12.346);
      expect(parseAmount('12.3456', currency: 'EUR'), 12.35);
      expect(parseAmount('1240.6', currency: 'JPY'), 1241.0);
    });

    test('leaves an empty field empty and marks nonsense', () {
      expect(parseAmount('  '), isNull);
      expect(parseAmount('lots'), isNaN);
      expect(parseAmount('-5'), isNaN);
      expect(parseAmount('1.24.5'), isNaN);
      expect(parseAmount('1,2,3'), isNaN);
      expect(parseAmount('1.240.50'), isNaN);
      expect(parseAmount(','), isNaN);
    });
  });

  group('formatMoney', () {
    test('formats known currencies and keeps unknown codes readable', () {
      expect(formatMoney(1240.5, 'EUR', locale: 'en_GB'), '€1,240.50');
      // JavaScript writes JP¥ in English; intl's symbol table has one ¥ for every language.
      expect(formatMoney(2400, 'JPY', locale: 'en_GB'), '¥2,400');
      expect(formatMoney(5, 'eur!', locale: 'en_GB'), '5.00 eur!');
    });

    test('writes the code where the only symbol is letters, as JavaScript does', () {
      expect(formatMoney(120, 'AED', locale: 'en_GB'), 'AED 120.00');
      expect(formatMoney(12, 'CHF', locale: 'en_GB'), 'CHF 12.00');
      expect(formatMoney(12, 'SEK', locale: 'en_GB'), 'SEK 12.00');
      expect(formatMoney(12, 'usd', locale: 'en_US'), r'$12.00');
    });
  });

  group('totalsByCurrency', () {
    test('adds up per currency without converting, largest first', () {
      expect(totalsByCurrency([(amount: 10.1, currency: 'EUR'), (amount: 200, currency: 'JPY'), (amount: 0.2, currency: 'EUR')]), [
        (currency: 'JPY', amount: 200.0),
        (currency: 'EUR', amount: 10.3),
      ]);
    });

    test("keeps each currency's own decimals", () {
      expect(totalsByCurrency([(amount: 12.345, currency: 'TND'), (amount: 1.001, currency: 'TND')]), [(currency: 'TND', amount: 13.346)]);
    });
  });
}
