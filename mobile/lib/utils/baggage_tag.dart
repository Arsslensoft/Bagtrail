/// IATA baggage tag parser, based on IATA Resolution 740.
///
/// 10-digit "license plate" format:
///   Position 1     → Tag source / type
///   Positions 2–4  → IATA 3-digit numeric airline prefix
///   Positions 5–9  → 5-digit sequential serial number
///   Position 10    → Check digit (weights [9,8,7,6,5,4,3,2,1], sum mod 10)
library;

const tagTypes = {
  '0': 'Interline',
  '1': 'Local / Online',
  '2': 'Rush / Expedite',
  '3': 'Transfer',
  '4': 'Crew Baggage',
  '5': 'Courier',
  '6': 'Transfer Rush',
  '7': 'Reserved',
  '8': 'Reserved',
  '9': 'Reserved',
};

class AirlineInfo {
  const AirlineInfo(this.name, this.iata);

  final String name;

  /// 2-letter IATA designator.
  final String iata;
}

/// IATA airline numeric prefix → airline. Source: IATA Resolution 740 / BSP airline prefix table.
const iataAirlines = {
  '001': AirlineInfo('American Airlines', 'AA'),
  '005': AirlineInfo('Continental Airlines', 'CO'),
  '006': AirlineInfo('Delta Air Lines', 'DL'),
  '012': AirlineInfo('Northwest Airlines', 'NW'),
  '014': AirlineInfo('Air Canada', 'AC'),
  '016': AirlineInfo('Aloha Airlines', 'AQ'),
  '017': AirlineInfo('Lufthansa', 'LH'),
  '020': AirlineInfo('Air India', 'AI'),
  '023': AirlineInfo('Air New Zealand', 'NZ'),
  '026': AirlineInfo('British Airways', 'BA'),
  '027': AirlineInfo('Alaska Airlines', 'AS'),
  '031': AirlineInfo('LOT Polish Airlines', 'LO'),
  '043': AirlineInfo('Malaysia Airlines', 'MH'),
  '048': AirlineInfo('Scandinavian Airlines', 'SK'),
  '057': AirlineInfo('KLM Royal Dutch Airlines', 'KL'),
  '064': AirlineInfo('Air Malta', 'KM'),
  '074': AirlineInfo('United Airlines', 'UA'),
  '077': AirlineInfo('Southwest Airlines', 'WN'),
  '081': AirlineInfo('Aer Lingus', 'EI'),
  '083': AirlineInfo('Iberia', 'IB'),
  '086': AirlineInfo('TAROM', 'RO'),
  '098': AirlineInfo('Qantas', 'QF'),
  '101': AirlineInfo('Air France', 'AF'),
  '105': AirlineInfo('Finnair', 'AY'),
  '112': AirlineInfo('Aeroflot', 'SU'),
  '117': AirlineInfo('Thai Airways', 'TG'),
  '120': AirlineInfo('Air China', 'CA'),
  '125': AirlineInfo('Singapore Airlines', 'SQ'),
  '131': AirlineInfo('Japan Airlines', 'JL'),
  '139': AirlineInfo('Vietnam Airlines', 'VN'),
  '145': AirlineInfo('Virgin Atlantic', 'VS'),
  '160': AirlineInfo('Cathay Pacific', 'CX'),
  '172': AirlineInfo('China Airlines', 'CI'),
  '176': AirlineInfo('Emirates', 'EK'),
  '180': AirlineInfo('Korean Air', 'KE'),
  '195': AirlineInfo('Alitalia', 'AZ'),
  '203': AirlineInfo('TAP Air Portugal', 'TP'),
  '205': AirlineInfo('All Nippon Airways', 'NH'),
  '214': AirlineInfo('Ryanair', 'FR'),
  '220': AirlineInfo('Turkish Airlines', 'TK'),
  '230': AirlineInfo('Etihad Airways', 'EY'),
  '235': AirlineInfo('Brussels Airlines', 'SN'),
  '251': AirlineInfo('Qatar Airways', 'QR'),
  '257': AirlineInfo('Austrian Airlines', 'OS'),
  '282': AirlineInfo('SWISS', 'LX'),
  '297': AirlineInfo('easyJet', 'U2'),
  '335': AirlineInfo('flydubai', 'FZ'),
  '365': AirlineInfo('IndiGo', '6E'),
  '397': AirlineInfo('Air Arabia', 'G9'),
  '440': AirlineInfo('WestJet', 'WS'),
  '519': AirlineInfo('Virgin Australia', 'VA'),
  '555': AirlineInfo('Wizz Air', 'W6'),
  '604': AirlineInfo('China Southern Airlines', 'CZ'),
  '618': AirlineInfo('China Eastern Airlines', 'MU'),
  '695': AirlineInfo('Hainan Airlines', 'HU'),
  '714': AirlineInfo('Asiana Airlines', 'OZ'),
  '784': AirlineInfo('Air Arabia Maroc', 'VC'),
  '829': AirlineInfo('Pegasus Airlines', 'PC'),
  '988': AirlineInfo('Philippine Airlines', 'PR'),
};

class BaggageTagInfo {
  const BaggageTagInfo({
    required this.raw,
    required this.typeDigit,
    required this.typeLabel,
    required this.prefix,
    required this.airline,
    required this.serial,
  });

  /// The 10 digits.
  final String raw;
  final String typeDigit;
  final String typeLabel;

  /// The airline's 3-digit numeric prefix.
  final String prefix;

  /// The airline, or null when the prefix is not in [iataAirlines].
  final AirlineInfo? airline;

  /// Set when the prefix is not in the lookup.
  String? get unknownPrefix => airline == null ? prefix : null;

  /// 6-digit serial (all digits after the 3-digit prefix).
  final String serial;
}

String _digits(String input) => input.replaceAll(RegExp(r'\D'), '');

/// Parses a baggage tag (exactly 10 digits; spaces and dashes are ignored),
/// or null when it is not 10 digits long.
BaggageTagInfo? parseBaggageTag(String input) {
  final digits = _digits(input);
  if (digits.length != 10) return null;
  final type = digits[0];
  final prefix = digits.substring(1, 4);
  return BaggageTagInfo(
    raw: digits,
    typeDigit: type,
    typeLabel: tagTypes[type] ?? 'Unknown',
    prefix: prefix,
    airline: iataAirlines[prefix],
    serial: digits.substring(4, 10),
  );
}

/// A partial or complete tag grouped for reading, as the traveller types:
/// `0576012345` → `0 576 012345`.
String formatBaggageTag(String input) {
  var d = _digits(input);
  if (d.length > 10) d = d.substring(0, 10);
  if (d.isEmpty) return '';
  return [d.substring(0, 1), if (d.length > 1) d.substring(1, d.length.clamp(1, 4)), if (d.length > 4) d.substring(4)].join(' ');
}
