/// Typical baggage limits per airline, for standard fares, compiled from the
/// airlines' published policies in October 2026 but not yet checked one by
/// one against each airline's page. They change, and basic fares often
/// include less, so the app always shows them as typical and lets the
/// traveller enter their own. Re-check them against the airlines' pages
/// before launch and twice a year after.
///
/// Checked: the weight limit per bag. Cabin: the weight limit for the main
/// cabin bag (null where the airline sets none) and its size.
library;

const rulesCompiledOn = '2026-10';

enum CabinClass { economy, premium, business, first }

/// Kilograms per checked bag, by cabin class. Classes not listed use the one below them.
class CheckedKg {
  const CheckedKg({required this.economy, this.premium, this.business, this.first});

  final double economy;
  final double? premium;
  final double? business;
  final double? first;

  /// The limit listed for [cabinClass] itself, or null when it uses the one below.
  double? listedFor(CabinClass cabinClass) => switch (cabinClass) {
    CabinClass.economy => economy,
    CabinClass.premium => premium,
    CabinClass.business => business,
    CabinClass.first => first,
  };
}

class AirlineRules {
  const AirlineRules({
    required this.name,
    required this.checkedKg,
    required this.cabinKg,
    required this.cabinSize,
    this.cabinKgFront,
    this.note,
  });

  final String name;
  final CheckedKg checkedKg;

  /// Kilograms for the cabin bag in economy; null when the airline sets no weight limit.
  final double? cabinKg;

  /// Kilograms for the cabin bag in business and first, where it differs; null where it doesn't.
  final double? cabinKgFront;
  final String cabinSize;
  final String? note;
}

const _standard = CheckedKg(economy: 23, business: 32);

const airlines = {
  // Americas
  'AA': AirlineRules(name: 'American Airlines', checkedKg: _standard, cabinKg: null, cabinSize: '56 × 36 × 23 cm'),
  'DL': AirlineRules(name: 'Delta Air Lines', checkedKg: _standard, cabinKg: null, cabinSize: '56 × 35 × 23 cm'),
  'UA': AirlineRules(
    name: 'United Airlines',
    checkedKg: _standard,
    cabinKg: null,
    cabinSize: '56 × 35 × 22 cm',
    note: 'Basic Economy includes only a personal item on most routes.',
  ),
  'B6': AirlineRules(
    name: 'JetBlue',
    checkedKg: _standard,
    cabinKg: null,
    cabinSize: '56 × 35 × 23 cm',
    note: 'Blue Basic includes only a personal item.',
  ),
  'WN': AirlineRules(name: 'Southwest Airlines', checkedKg: CheckedKg(economy: 23), cabinKg: null, cabinSize: '61 × 41 × 25 cm'),
  'AC': AirlineRules(name: 'Air Canada', checkedKg: _standard, cabinKg: null, cabinSize: '55 × 40 × 23 cm'),
  // Europe
  'BA': AirlineRules(name: 'British Airways', checkedKg: _standard, cabinKg: 23, cabinSize: '56 × 45 × 25 cm'),
  'VS': AirlineRules(name: 'Virgin Atlantic', checkedKg: _standard, cabinKg: 10, cabinKgFront: 12, cabinSize: '56 × 36 × 23 cm'),
  'LH': AirlineRules(name: 'Lufthansa', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 23 cm'),
  'LX': AirlineRules(name: 'Swiss', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 23 cm'),
  'OS': AirlineRules(name: 'Austrian Airlines', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 23 cm'),
  'AF': AirlineRules(
    name: 'Air France',
    checkedKg: _standard,
    cabinKg: 12,
    cabinKgFront: 18,
    cabinSize: '55 × 35 × 25 cm',
    note: 'The cabin weight covers the cabin bag and the personal item together.',
  ),
  'KL': AirlineRules(
    name: 'KLM',
    checkedKg: _standard,
    cabinKg: 12,
    cabinKgFront: 18,
    cabinSize: '55 × 35 × 25 cm',
    note: 'The cabin weight covers the cabin bag and the personal item together.',
  ),
  'AZ': AirlineRules(name: 'ITA Airways', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 35 × 25 cm'),
  'TP': AirlineRules(name: 'TAP Air Portugal', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 20 cm'),
  'SK': AirlineRules(name: 'SAS', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 23 cm'),
  'AY': AirlineRules(name: 'Finnair', checkedKg: _standard, cabinKg: 8, cabinSize: '56 × 45 × 25 cm'),
  'FR': AirlineRules(
    name: 'Ryanair',
    checkedKg: CheckedKg(economy: 20),
    cabinKg: 10,
    cabinSize: '55 × 40 × 20 cm',
    note: 'Fares without Priority include only a small bag under the seat, 40 × 20 × 25 cm. Checked bags are bought separately.',
  ),
  'U2': AirlineRules(
    name: 'easyJet',
    checkedKg: CheckedKg(economy: 23),
    cabinKg: 15,
    cabinSize: '56 × 45 × 25 cm',
    note: 'Standard fares include only a small bag under the seat, 45 × 36 × 20 cm. Checked bags are bought separately.',
  ),
  'W6': AirlineRules(
    name: 'Wizz Air',
    checkedKg: CheckedKg(economy: 20),
    cabinKg: 10,
    cabinSize: '55 × 40 × 23 cm',
    note: 'Fares without Priority include only a small bag under the seat, 40 × 30 × 20 cm. Checked bags are bought separately.',
  ),
  // Middle East, Asia, Pacific
  'EK': AirlineRules(
    name: 'Emirates',
    checkedKg: CheckedKg(economy: 25, premium: 35, business: 40, first: 50),
    cabinKg: 7,
    cabinSize: '55 × 38 × 20 cm',
    note: 'Economy allowances run from 20 to 35 kg by fare. Flights to the Americas use 2 bags of 23 kg.',
  ),
  'QR': AirlineRules(
    name: 'Qatar Airways',
    checkedKg: CheckedKg(economy: 25, business: 40, first: 50),
    cabinKg: 7,
    cabinKgFront: 15,
    cabinSize: '50 × 37 × 25 cm',
    note: 'Economy allowances run from 25 to 35 kg by fare.',
  ),
  'SQ': AirlineRules(
    name: 'Singapore Airlines',
    checkedKg: CheckedKg(economy: 25, premium: 35, business: 40, first: 50),
    cabinKg: 7,
    cabinSize: '115 cm in total',
    note: 'Economy allowances run from 25 to 35 kg by fare.',
  ),
  'CX': AirlineRules(
    name: 'Cathay Pacific',
    checkedKg: CheckedKg(economy: 23, premium: 25, business: 32),
    cabinKg: 7,
    cabinKgFront: 10,
    cabinSize: '56 × 36 × 23 cm',
  ),
  'NH': AirlineRules(name: 'ANA', checkedKg: _standard, cabinKg: 10, cabinSize: '55 × 40 × 25 cm'),
  'JL': AirlineRules(name: 'Japan Airlines', checkedKg: _standard, cabinKg: 10, cabinSize: '55 × 40 × 25 cm'),
  'KE': AirlineRules(name: 'Korean Air', checkedKg: _standard, cabinKg: 10, cabinSize: '55 × 40 × 20 cm'),
  'QF': AirlineRules(name: 'Qantas', checkedKg: _standard, cabinKg: 7, cabinSize: '56 × 36 × 23 cm'),
};

/// Used when the airline is unknown or not listed: the most common standard-fare limits.
const typicalRules = AirlineRules(name: 'Most airlines', checkedKg: _standard, cabinKg: 8, cabinSize: '55 × 40 × 23 cm');

const _checkedFallback = [CabinClass.first, CabinClass.business, CabinClass.premium, CabinClass.economy];

double checkedLimitKg(AirlineRules rules, CabinClass cabinClass) {
  for (final c in _checkedFallback.skip(_checkedFallback.indexOf(cabinClass))) {
    final kg = rules.checkedKg.listedFor(c);
    if (kg != null) return kg;
  }
  return rules.checkedKg.economy;
}

double? cabinLimitKg(AirlineRules rules, CabinClass cabinClass) =>
    (cabinClass == CabinClass.business || cabinClass == CabinClass.first) && rules.cabinKgFront != null
    ? rules.cabinKgFront
    : rules.cabinKg;
