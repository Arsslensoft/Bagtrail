import 'dart:math';

import 'package:collection/collection.dart';

/// What a pack size says about one unit: its volume for liquids, its net weight otherwise.
class NetContent {
  const NetContent({this.ml, this.grams});

  final int? ml;
  final int? grams;

  @override
  bool operator ==(Object other) => other is NetContent && other.ml == ml && other.grams == grams;

  @override
  int get hashCode => Object.hash(ml, grams);

  @override
  String toString() => 'NetContent(ml: $ml, grams: $grams)';
}

const _mlPer = {'ml': 1.0, 'cl': 10.0, 'dl': 100.0, 'l': 1000.0, 'fl oz': 29.5735};
const _gramsPer = {'mg': 0.001, 'g': 1.0, 'kg': 1000.0, 'oz': 28.3495, 'lb': 453.592, 'lbs': 453.592};
const _metric = {'ml', 'cl', 'dl', 'l', 'mg', 'g', 'kg'};

/// Labels print 100 ml, the travel size, as 3.4 fl oz, which converts to
/// 100.55 ml. Up to that, a size in fluid ounces holds no more than 100 ml,
/// or every travel-size bottle sold by the ounce would be too big to fly.
const _travelSizeFlOz = 3.4;

/// The most millilitres or grams a size can come to. No bag holds a cubic
/// metre or a tonne: a bigger size is a typo, or an edit to the databases,
/// and is read as no size at all.
const _mostUnits = 1000000;

// `6 x 33 cl`, `250ml`, `1,5 L`, `3.4 fl. oz`, `500 g`. The unit must not run into another word.
// A match starts only where a run of digits does (`(?<!\d)`): tried from
// inside a run too, every digit of it would read the rest of the run again,
// and a long run of digits would take time growing with its square.
final _amount = RegExp(
  r'(?<!\d)(?:(\d+)\s*[x×*]\s*)?(\d+(?:[.,]\d+)?)\s*(fl\.?\s*oz|ml|cl|dl|l|mg|kg|g|oz|lbs?)(?![a-z])',
  caseSensitive: false,
);

/// The most of a pack size that is read. Sizes as the databases store them
/// are a few words long; the text can also come from imports and other
/// phones, at any length.
const _maxText = 100;

String _unitOf(RegExpMatch match) {
  final unit = match.group(3)!;
  return unit.startsWith('fl') ? 'fl oz' : unit;
}

/// Reads the pack size printed on a product, as the Open Food Facts databases
/// store it: `250 ml`, `1.5 L`, `6 x 33 cl`, `500 g`, `3.4 fl oz (100 ml)`.
/// The first metric size given wins, since a size in ounces or pounds beside
/// it was rounded from it, else the first size; a multipack counts as one
/// item holding all of it.
NetContent? parseNetContent(String? text) {
  if (text == null || text.isEmpty) return null;
  final clipped = text.length > _maxText ? text.substring(0, _maxText) : text;
  final matches = _amount.allMatches(clipped.toLowerCase());
  final match = matches.firstWhereOrNull((m) => _metric.contains(_unitOf(m))) ?? matches.firstOrNull;
  if (match == null) return null;
  final unit = _unitOf(match);
  final perUnit = _mlPer[unit] ?? _gramsPer[unit];
  // Parsed without throwing: the text comes from the databases, imports and
  // other phones, and a count too long for an int would break every screen
  // that weighs the bag.
  final count = match.group(1);
  final times = count == null ? 1 : int.tryParse(count);
  final size = double.tryParse(match.group(2)!.replaceFirst(',', '.'));
  if (perUnit == null || times == null || size == null) return null;
  final amount = size * times;
  final units = amount * perUnit;
  if (!units.isFinite || units <= 0 || units > _mostUnits) return null;
  if (!_mlPer.containsKey(unit)) return NetContent(grams: units.round());
  return NetContent(ml: unit == 'fl oz' && amount <= _travelSizeFlOz ? min(units.round(), 100) : units.round());
}
