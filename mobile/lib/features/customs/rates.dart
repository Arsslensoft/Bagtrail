import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/assets.dart';
import '../../core/json.dart';

/// The exchange rates shipped with the app, which `tool/rates.py` writes.
/// They age with the release, so whatever is converted with them says their
/// [date].
class Rates {
  const Rates({required this.date, required this.perEuro});

  factory Rates.parse(String text) {
    final json = asMap(jsonDecode(text)) ?? const {};
    return Rates(
      date: asString(json['date']) ?? '',
      perEuro: {for (final MapEntry(:key, :value) in (asMap(json['perEuro']) ?? const <String, Object?>{}).entries) key: ?asDouble(value)},
    );
  }

  /// The day the rates are from, YYYY-MM-DD.
  final String date;

  /// Units of each currency that one euro buys.
  final Map<String, double> perEuro;

  /// [amount] in another currency, or null when either has no rate.
  double? convert(double amount, String from, String to) => switch ((perEuro[from.toUpperCase()], perEuro[to.toUpperCase()])) {
    (final a?, final b?) when a > 0 && b > 0 => amount / a * b,
    _ => null,
  };
}

final ratesProvider = FutureProvider<Rates>((ref) async => Rates.parse(await readAsset('assets/rates.json')));
