/// Lenient readers for JSON that came from disk, an import file or the
/// network: a value of the wrong type reads as missing instead of throwing.
library;

typedef JsonMap = Map<String, Object?>;

/// [value] as a JSON object, or null.
JsonMap? asMap(Object? value) => value is Map ? value.cast<String, Object?>() : null;

/// [value] as a JSON array, or an empty list.
List<Object?> asList(Object? value) => value is List ? value.cast<Object?>() : const [];

String? asString(Object? value) => value is String ? value : null;

/// A non-empty string, else null.
String? asText(Object? value) => value is String && value.isNotEmpty ? value : null;

bool? asBool(Object? value) => value is bool ? value : null;

/// A finite number, else null.
num? asNum(Object? value) => value is num && value.isFinite ? value : null;

double? asDouble(Object? value) => asNum(value)?.toDouble();

int? asInt(Object? value) => asNum(value)?.toInt();

/// A finite number of at least zero, else null.
double? asAmount(Object? value) {
  final n = asNum(value);
  return n != null && n >= 0 ? n.toDouble() : null;
}

/// [value] as JSON writes it, with whole doubles as integers: `20` where
/// Dart's `jsonEncode` would write `20.0`, as JavaScript does.
Object? jsNumber(num? value) {
  if (value == null) return null;
  if (value is double && value.isFinite && value == value.truncateToDouble() && value.abs() < 9007199254740992) {
    return value.toInt();
  }
  return value;
}

/// A JSON object without its null entries, as `JSON.stringify` leaves
/// undefined fields out.
JsonMap compactJson(Map<String, Object?> map) => {for (final MapEntry(:key, :value) in map.entries) key: ?value};

/// The entries of [json] whose keys aren't in [known]: fields a newer
/// version of the app wrote, kept so that saving here doesn't drop them.
JsonMap unknownFields(JsonMap json, Set<String> known) => {
  for (final MapEntry(:key, :value) in json.entries)
    if (!known.contains(key)) key: value,
};
