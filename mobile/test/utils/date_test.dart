import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/utils/date.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final _now = DateTime.utc(2026, 10, 12, 12);
String _ago(int seconds) => isoString(_now.subtract(Duration(seconds: seconds)));

void main() {
  setUpAll(initializeDateFormatting);

  group('formatDistanceToNow', () {
    for (final (seconds, expected) in [
      (0, 'just now'),
      (59, 'just now'),
      (60, '1m ago'),
      (59 * 60, '59m ago'),
      (3600, '1h ago'),
      (23 * 3600, '23h ago'),
      (86400, '1d ago'),
      (29 * 86400, '29d ago'),
    ]) {
      test('$seconds seconds ago reads "$expected"', () => expect(formatDistanceToNow(_ago(seconds), now: _now), expected));
    }

    test('switches to a calendar date after 30 days', () {
      final label = formatDistanceToNow(_ago(45 * 86400), now: _now);
      expect(label, contains('2026'));
      expect(label, isNot(contains('ago')));
    });

    test('treats timestamps in the future as just now', () => expect(formatDistanceToNow(_ago(-3600), now: _now), 'just now'));

    test('reads text that is not a date as nothing', () => expect(formatDistanceToNow('soon', now: _now), ''));
  });
}
