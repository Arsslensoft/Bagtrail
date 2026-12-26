import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';

import '../models/luggage.dart';

/// Offered first in currency pickers; any other ISO 4217 code can still be typed.
const commonCurrencies = [
  'EUR', 'USD', 'GBP', 'CHF', 'CAD', 'AUD', 'NZD', 'JPY', 'CNY', 'HKD', 'SGD', 'KRW', 'INR', //
  'AED', 'SAR', 'QAR', 'TRY', 'MAD', 'TND', 'DZD', 'EGP', 'ZAR', 'BRL', 'MXN', 'SEK', 'NOK', 'DKK', 'PLN', 'CZK', 'HUF', 'THB',
];

const _euroRegions = {
  'AT', 'BE', 'HR', 'CY', 'EE', 'FI', 'FR', 'DE', 'GR', 'IE', 'IT', 'LV', 'LT', 'LU', 'MT', 'NL', 'PT', 'SK', 'SI', 'ES', //
  'AD', 'MC', 'SM', 'VA', 'ME', 'XK',
};

const _regionCurrency = {
  'US': 'USD', 'GB': 'GBP', 'CH': 'CHF', 'LI': 'CHF', 'CA': 'CAD', 'AU': 'AUD', 'NZ': 'NZD', 'JP': 'JPY', 'CN': 'CNY', //
  'HK': 'HKD', 'SG': 'SGD', 'KR': 'KRW', 'IN': 'INR', 'AE': 'AED', 'SA': 'SAR', 'QA': 'QAR', 'TR': 'TRY', 'MA': 'MAD',
  'TN': 'TND', 'DZ': 'DZD', 'EG': 'EGP', 'ZA': 'ZAR', 'BR': 'BRL', 'MX': 'MXN', 'SE': 'SEK', 'NO': 'NOK', 'DK': 'DKK',
  'PL': 'PLN', 'CZ': 'CZK', 'HU': 'HUF', 'TH': 'THB',
};

/// The region a language alone most likely means, as `Intl.Locale.maximize`
/// gives it, for the languages whose region decides a currency above.
const _likelyRegion = {
  'en': 'US', 'fr': 'FR', 'de': 'DE', 'es': 'ES', 'it': 'IT', 'pt': 'BR', 'nl': 'NL', 'ja': 'JP', 'zh': 'CN', 'ko': 'KR', //
  'ar': 'EG', 'tr': 'TR', 'th': 'TH', 'sv': 'SE', 'nb': 'NO', 'no': 'NO', 'da': 'DK', 'pl': 'PL', 'cs': 'CZ', 'hu': 'HU',
  'fi': 'FI', 'el': 'GR', 'hi': 'IN', 'af': 'ZA', 'et': 'EE', 'lv': 'LV', 'lt': 'LT', 'sk': 'SK', 'sl': 'SI', 'hr': 'HR',
  'mt': 'MT', 'ga': 'IE',
};

/// The region of a locale like `fr-TN` or `fr_TN`, or the one its language
/// most likely means; null when it names neither.
String? _regionOf(String locale) {
  final parts = locale.trim().split(RegExp('[-_]'));
  if (parts.isEmpty || !RegExp(r'^[A-Za-z]{2,3}$').hasMatch(parts.first)) return null;
  for (final part in parts.skip(1)) {
    if (RegExp(r'^([A-Za-z]{2}|\d{3})$').hasMatch(part)) return part.toUpperCase();
  }
  return _likelyRegion[parts.first.toLowerCase()];
}

/// `fr-TN` → TND, `de-DE` → EUR; EUR when the locale names no known region.
String currencyForLocale(String locale) {
  final region = _regionOf(locale);
  if (region == null || _euroRegions.contains(region)) return 'EUR';
  return _regionCurrency[region] ?? 'EUR';
}

/// The currency the traveller used last, else the one of their phone's region.
String defaultCurrency(List<Luggage> luggages, {String? locale}) {
  final latest = luggages
      .expand((l) => l.products)
      .where((p) => p.currency != null)
      .sorted((a, b) => b.addedAt.compareTo(a.addedAt))
      .firstOrNull;
  return latest?.currency ?? currencyForLocale(locale ?? Platform.localeName);
}

bool isCurrencyCode(String code) => RegExp(r'^[A-Z]{3}$').hasMatch(code);

/// `€1,240.50`, `AED 120.00`, or `1,240.50 XYZ` for something that is not a
/// currency code.
///
/// A currency whose symbol is a sign, like € or $, is written with it. One
/// whose symbol is only letters, like intl's "dh" for the dirham or "kr" for
/// the krona, is written with its code instead, as JavaScript's
/// Intl.NumberFormat does in English, so it can't be mistaken for another.
String formatMoney(double amount, String currency, {String? locale}) {
  if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(currency)) return '${amount.toStringAsFixed(2)} $currency';
  final code = currency.toUpperCase();
  try {
    final simple = NumberFormat.simpleCurrency(locale: locale, name: code);
    if (!RegExp(r'^[A-Za-z.]+$').hasMatch(simple.currencySymbol)) return simple.format(amount);
    return NumberFormat.currency(locale: locale, name: code, symbol: '$code ', decimalDigits: simple.decimalDigits).format(amount);
  } catch (_) {
    return '${amount.toStringAsFixed(2)} $currency';
  }
}

/// How many digits [currency] has after the decimal point, as intl knows
/// it: 2 for EUR, 0 for JPY, 3 for TND. 2 for a code it doesn't know.
int currencyDecimals(String? currency) {
  final code = currency?.trim().toUpperCase();
  if (code == null || !isCurrencyCode(code)) return 2;
  try {
    return NumberFormat.simpleCurrency(name: code).decimalDigits ?? 2;
  } catch (_) {
    return 2;
  }
}

double _roundTo(double amount, int decimals) {
  final scale = pow(10, decimals);
  return (amount * scale).roundToDouble() / scale;
}

final _oneSeparator = RegExp(r'^(\d*)[.,](\d*)$');
final _groupedOrDecimal = RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$');
final _groupedOnly = RegExp(r'^\d{1,3}([.,])\d{3}(?:\1\d{3})*$');
final _groupedWithDecimals = RegExp(r'^(\d{1,3}([.,])\d{3}(?:\2\d{3})*)([.,])(\d+)$');

/// [text] as Dart reads a number: no thousands separators, and a point
/// before the decimals. Null when it isn't a number, or when it can't be
/// told which of the two its one separator is.
String? _plainNumber(String text, int decimals) {
  if (RegExp(r'^\d+$').hasMatch(text)) return text;
  if (_groupedWithDecimals.firstMatch(text) case final m? when m[2] != m[3]) return '${m[1]!.replaceAll(m[2]!, '')}.${m[4]}';
  // `1,240` or `1.240` is a thousand and more, or a little over one: what
  // the currency counts in after the point decides, and when it can't, the
  // traveller is asked to write it again rather than one being guessed.
  if (_groupedOrDecimal.hasMatch(text)) {
    if (decimals == 3) return text.replaceFirst(',', '.');
    if (decimals == 0) return text.replaceAll(RegExp('[.,]'), '');
    return null;
  }
  if (_oneSeparator.firstMatch(text) case final m? when '${m[1]}${m[2]}'.isNotEmpty) return '${m[1]}.${m[2]}';
  if (_groupedOnly.hasMatch(text)) return text.replaceAll(RegExp('[.,]'), '');
  return null;
}

/// `12,5`, `12.50`, `1 240,50`, `1.240,50` or `1,240.50` → the amount,
/// rounded to [currency]'s own decimals (2 when it is null); null for an
/// empty field, NaN for anything else.
///
/// With a comma and a point both, the last is the decimal one. A lone
/// separator before exactly three digits, as in `1,240`, is the decimal one
/// for a currency with three decimals, like TND, groups thousands for one
/// with none, like JPY, and is refused for any other, since a wrong guess
/// would save 1.24 for 1240 or the other way round.
double? parseAmount(String text, {String? currency}) {
  final compact = text.trim().replaceAll(RegExp(r'\s'), '');
  if (compact.isEmpty) return null;
  final decimals = currencyDecimals(currency);
  final plain = _plainNumber(compact, decimals);
  final value = plain == null ? null : double.tryParse(plain);
  return value != null && value.isFinite && value >= 0 ? _roundTo(value, decimals) : double.nan;
}

/// Sums amounts per currency, without converting between them, largest
/// first, each rounded to its currency's own decimals.
List<({String currency, double amount})> totalsByCurrency(Iterable<({double amount, String currency})> entries) {
  final totals = <String, double>{};
  for (final (:amount, :currency) in entries) {
    totals[currency] = (totals[currency] ?? 0) + amount;
  }
  return [for (final MapEntry(:key, :value) in totals.entries) (currency: key, amount: _roundTo(value, currencyDecimals(key)))]
      .sorted((a, b) => b.amount.compareTo(a.amount));
}
