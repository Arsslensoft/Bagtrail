/// The record's event chain, and the canonical JSON that it and the seals
/// are hashed over.
///
/// A record is checked by hashing it again, so [canonicalJson] has to write
/// exactly the same bytes every time: one differently formatted number and
/// every existing record reads as tampered with. The text is what
/// JavaScript's `JSON.stringify` gives for the value with its keys sorted.
/// Dart's `jsonEncode` writes `20.0` where JavaScript writes `20`, so this
/// has its own encoder, tested against text and hashes made in JavaScript.
library;

import '../../core/json.dart';
import '../../core/time.dart';
import 'models.dart';
import 'sha256.dart';

/// JSON with keys sorted at every level, so the same data always gives the
/// same text, written exactly as JavaScript's `JSON.stringify` writes it:
///
/// - numbers as JavaScript prints them ([jsNumberString]); NaN and the
///   infinities as `null`;
/// - strings with `JSON.stringify`'s escapes, lone surrogates as `\udxxx`;
/// - keys sorted by UTF-16 code units, except that keys which are array
///   indices (`0`, `7`, `42`) come first in numeric order, as a JavaScript
///   object lists them.
///
/// [value] is decoded JSON: null, bools, numbers, strings, lists and maps.
/// Unset fields must be left out of maps: a null value is written as
/// `null`.
String canonicalJson(Object? value) {
  final out = StringBuffer();
  _writeJson(out, value);
  return out.toString();
}

void _writeJson(StringBuffer out, Object? value) {
  switch (value) {
    case null:
      out.write('null');
    case final bool flag:
      out.write(flag ? 'true' : 'false');
    case final num number:
      out.write(number.isFinite ? jsNumberString(number) : 'null');
    case final String text:
      _writeString(out, text);
    case final List<Object?> list:
      out.writeCharCode(0x5b);
      for (var i = 0; i < list.length; i++) {
        if (i > 0) out.writeCharCode(0x2c);
        _writeJson(out, list[i]);
      }
      out.writeCharCode(0x5d);
    case final Map<Object?, Object?> map:
      final entries = {for (final MapEntry(:key, :value) in map.entries) '$key': value};
      out.writeCharCode(0x7b);
      var first = true;
      for (final key in _keyOrder(entries.keys)) {
        if (!first) out.writeCharCode(0x2c);
        first = false;
        _writeString(out, key);
        out.writeCharCode(0x3a);
        _writeJson(out, entries[key]);
      }
      out.writeCharCode(0x7d);
    default:
      throw ArgumentError.value(value, 'value', 'Not JSON');
  }
}

/// The order a JavaScript object built from the sorted keys lists them in:
/// array indices first, by value, then the other keys as sorted. Dart's
/// `String.compareTo` compares UTF-16 code units, as JavaScript's default
/// sort does.
List<String> _keyOrder(Iterable<String> keys) {
  final indices = <String>[];
  final names = <String>[];
  for (final key in keys) {
    (_isArrayIndex(key) ? indices : names).add(key);
  }
  indices.sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  names.sort();
  return [...indices, ...names];
}

/// Whether [key] is how JavaScript writes an integer from 0 to 2³² − 2,
/// which objects keep apart from their other keys.
bool _isArrayIndex(String key) {
  if (key.isEmpty || key.length > 10) return false;
  if (key.length > 1 && key.codeUnitAt(0) == 0x30) return false;
  for (var i = 0; i < key.length; i++) {
    final unit = key.codeUnitAt(i);
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return int.parse(key) <= 4294967294;
}

const _shortEscapes = {0x08: r'\b', 0x09: r'\t', 0x0a: r'\n', 0x0c: r'\f', 0x0d: r'\r', 0x22: r'\"', 0x5c: r'\\'};

/// [text] quoted as `JSON.stringify` quotes it: the short escapes, other
/// control characters and lone surrogates as `\u` with lower-case hex, and
/// everything else, `/`, U+2028 and U+2029 included, as it is.
void _writeString(StringBuffer out, String text) {
  out.writeCharCode(0x22);
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    String? escape;
    if (unit < 0x20 || unit == 0x22 || unit == 0x5c) {
      escape = _shortEscapes[unit] ?? '\\u${unit.toRadixString(16).padLeft(4, '0')}';
    } else if (unit >= 0xd800 && unit <= 0xdfff) {
      final pairs = unit <= 0xdbff && i + 1 < text.length && (text.codeUnitAt(i + 1) & 0xfc00) == 0xdc00;
      if (pairs) {
        i++;
        continue;
      }
      escape = '\\u${unit.toRadixString(16)}';
    }
    if (escape != null) {
      out
        ..write(text.substring(start, i))
        ..write(escape);
      start = i + 1;
    }
  }
  out
    ..write(text.substring(start))
    ..writeCharCode(0x22);
}

/// Integers up to this size are exact in a double, as JavaScript holds every number.
const _maxExactInt = 9007199254740992;

/// [value] as JavaScript's `String(number)` writes it: `20` for twenty,
/// whether an int or a double; the shortest digits that read back as the
/// same double; plain notation from 1e-6 up to 1e21 and exponents outside
/// it (`1e+21`, `1.5e-7`); `0` for negative zero. An int too large for a
/// double is first rounded to one, as JavaScript would have read it.
String jsNumberString(num value) {
  if (value is int && value >= -_maxExactInt && value <= _maxExactInt) return value.toString();
  final number = value.toDouble();
  if (number.isNaN) return 'NaN';
  if (number.isInfinite) return number > 0 ? 'Infinity' : '-Infinity';
  if (number == 0) return '0';

  // The shortest digits that round-trip, and the exponent: "1.2345e+2".
  final exponential = number.abs().toStringAsExponential();
  final e = exponential.indexOf('e');
  final digits = exponential.substring(0, e).replaceFirst('.', '');
  final k = digits.length;
  // The decimal point goes after the n-th digit (Number::toString in ECMA-262).
  final n = int.parse(exponential.substring(e + 1)) + 1;

  final String text;
  if (k <= n && n <= 21) {
    text = digits + '0' * (n - k);
  } else if (0 < n && n <= 21) {
    text = '${digits.substring(0, n)}.${digits.substring(n)}';
  } else if (-6 < n && n <= 0) {
    text = '0.${'0' * -n}$digits';
  } else {
    final exponent = n - 1;
    final mantissa = k == 1 ? digits : '${digits[0]}.${digits.substring(1)}';
    text = '${mantissa}e${exponent < 0 ? '-' : '+'}${exponent.abs()}';
  }
  return number < 0 ? '-$text' : text;
}

/// The `prev` of the first event.
const genesis = '0000000000000000000000000000000000000000000000000000000000000000';

/// The hash an event must carry: SHA-256 of its other fields as canonical
/// JSON. Its own [GuardEvent.hash] is ignored.
String eventHash(GuardEvent event) =>
    sha256HexSync(canonicalJson({'seq': event.seq, 'at': event.at, 'type': event.type, 'data': event.data, 'prev': event.prev}));

/// Hash of the last event, which stands for the whole chain.
String chainHead(List<GuardEvent> events) => events.isEmpty ? genesis : events.last.hash;

/// The chain with one more event linked to its last, made [at] (now when
/// not given).
///
/// [data] should leave out fields that are not set; a null value goes into
/// the chain as `null`, which is how a cleared detail shows. Numbers are
/// stored as JavaScript would write them, so a whole double is saved as
/// `20`.
List<GuardEvent> appendEvent(List<GuardEvent> events, GuardEventType type, [JsonMap data = const {}, String? at]) {
  final unhashed = GuardEvent(
    seq: events.length + 1,
    at: at ?? isoString(DateTime.now()),
    type: type.json,
    data: {for (final MapEntry(:key, :value) in data.entries) key: _jsonValue(value)},
    prev: chainHead(events),
    hash: '',
  );
  return [
    ...events,
    GuardEvent(
      seq: unhashed.seq,
      at: unhashed.at,
      type: unhashed.type,
      data: unhashed.data,
      prev: unhashed.prev,
      hash: eventHash(unhashed),
    ),
  ];
}

/// [value] as JavaScript would keep it after a save: whole doubles as ints,
/// NaN and the infinities as null, every map keyed by strings.
Object? _jsonValue(Object? value) => switch (value) {
  final num number => number.isFinite ? jsNumber(number) : null,
  final List<Object?> list => [for (final item in list) _jsonValue(item)],
  final Map<Object?, Object?> map => <String, Object?>{for (final MapEntry(:key, :value) in map.entries) '$key': _jsonValue(value)},
  _ => value,
};

/// What [verifyChain] found: [ok], or the first `seq` that doesn't hold in [brokenAt].
typedef ChainCheck = ({bool ok, int? brokenAt});

/// Whether every event still carries its own hash and its predecessor's;
/// `brokenAt` is the first `seq` that doesn't.
ChainCheck verifyChain(List<GuardEvent> events) {
  var prev = genesis;
  for (final (i, event) in events.indexed) {
    if (event.seq != i + 1 || event.prev != prev || event.hash != eventHash(event)) return (ok: false, brokenAt: i + 1);
    prev = event.hash;
  }
  return (ok: true, brokenAt: null);
}
