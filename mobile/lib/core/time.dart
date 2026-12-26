/// Dates as the records store them: ISO 8601 text, which JavaScript wrote
/// with `Date.prototype.toISOString`.
library;

/// [time] in UTC as `2026-10-15T08:40:00.000Z`: milliseconds, never
/// microseconds, exactly as JavaScript's `toISOString` writes it. Use it for
/// every timestamp the app saves, so records written by either app look the
/// same, and so hashed events keep one format.
String isoString(DateTime time) {
  final utc = time.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final year = utc.year >= 0 && utc.year <= 9999
      ? utc.year.toString().padLeft(4, '0')
      : '${utc.year < 0 ? '-' : '+'}${utc.year.abs().toString().padLeft(6, '0')}';
  return '$year-${two(utc.month)}-${two(utc.day)}T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}'
      '.${utc.millisecond.toString().padLeft(3, '0')}Z';
}

/// The current time as [isoString] writes it.
String nowIso([DateTime Function() now = DateTime.now]) => isoString(now());

/// Reads ISO 8601 text, or null when it is missing or not a date. Text
/// without a zone, like `2026-10-15T08:40` from a date-time field, is local
/// time, as in JavaScript.
DateTime? parseIso(String? text) => text == null || text.isEmpty ? null : DateTime.tryParse(text);

/// `2026-10-15`, the local calendar date of [time].
String isoDate(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
