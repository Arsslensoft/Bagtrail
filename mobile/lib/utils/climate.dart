import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/assets.dart';

/// What the weather is usually like over some days: not a forecast.
class UsualWeather {
  const UsualWeather({required this.lowC, required this.highC, required this.rainMm});

  /// The usual temperature at night and by day. Over several months, the
  /// coldest month's nights and the warmest month's days.
  final int lowC;
  final int highC;

  /// Rain and melted snow in a month; over several, in the wettest.
  final int rainMm;

  @override
  bool operator ==(Object other) => other is UsualWeather && other.lowC == lowC && other.highC == highC && other.rainMm == rainMm;

  @override
  int get hashCode => Object.hash(lowC, highC, rainMm);

  @override
  String toString() => 'UsualWeather($lowC to $highC °C, $rainMm mm)';
}

/// The airport that stands for a city's code, which has no weather of its own.
const _cityAirports = {
  'NYC': 'JFK',
  'LON': 'LHR',
  'PAR': 'CDG',
  'ROM': 'FCO',
  'MIL': 'MXP',
  'TYO': 'HND',
  'SEL': 'ICN',
  'BUE': 'EZE',
  'RIO': 'GIG',
};

/// The usual weather at each airport by month, as `tool/climate.py` wrote it
/// from NASA POWER's averages for 2001 to 2025: `code|` and 36 bytes.
class ClimateTable {
  ClimateTable.parse(String text) {
    for (final line in const LineSplitter().convert(text)) {
      if (line.length > 4 && line[3] == '|') _rows[line.substring(0, 3)] = line.substring(4);
    }
  }

  final _rows = <String, String>{};

  int get length => _rows.length;

  Uint8List? _months(String code) {
    final key = code.trim().toUpperCase();
    final row = _rows[_cityAirports[key] ?? key];
    return row == null ? null : base64.decode(row);
  }

  /// The usual weather at airport [code] in [months], numbered from 1, or
  /// null for an airport the table doesn't hold.
  UsualWeather? at(String code, Iterable<int> months) {
    final bytes = _months(code);
    if (bytes == null || months.isEmpty) return null;
    return UsualWeather(
      lowC: [for (final m in months) bytes[m - 1] - 60].reduce(math.min),
      highC: [for (final m in months) bytes[m + 11] - 60].reduce(math.max),
      rainMm: [for (final m in months) bytes[m + 23] * 2].reduce(math.max),
    );
  }
}

/// The months, numbered from 1 and in order, that a stay of [nights] from
/// [firstDay] (YYYY-MM-DD) touches; empty when the day isn't one. A month it
/// only touches with a day or two at one end is left out.
List<int> monthsOfStay(String? firstDay, int nights) {
  final from = firstDay == null ? null : DateTime.tryParse(firstDay);
  if (from == null) return const [];
  final days = <int, int>{};
  for (var i = 0; i <= math.min(nights, 365); i++) {
    final month = DateTime.utc(from.year, from.month, from.day + i).month;
    days[month] = (days[month] ?? 0) + 1;
  }
  final most = days.values.reduce(math.max);
  return [
    for (final MapEntry(key: month, value: count) in days.entries)
      if (count > 2 || count == most) month,
  ];
}

/// The weather table shipped with the app, read once when first needed.
final climateTableProvider = FutureProvider<ClimateTable>((ref) async => ClimateTable.parse(await readAsset('assets/climate.txt')));
