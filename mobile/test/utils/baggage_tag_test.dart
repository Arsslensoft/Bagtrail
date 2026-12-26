import 'package:bagtrail/utils/baggage_tag.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseBaggageTag', () {
    test('splits a 10-digit tag into type, airline and serial', () {
      final info = parseBaggageTag('0057123456')!;
      expect(info.raw, '0057123456');
      expect(info.typeDigit, '0');
      expect(info.typeLabel, 'Interline');
      expect(info.prefix, '057');
      expect(info.airline?.name, 'KLM Royal Dutch Airlines');
      expect(info.airline?.iata, 'KL');
      expect(info.unknownPrefix, isNull);
      expect(info.serial, '123456');
    });

    test('ignores spaces and dashes in the input', () {
      final info = parseBaggageTag('1 220-123 456');
      expect(info?.raw, '1220123456');
      expect(info?.typeLabel, 'Local / Online');
      expect(info?.airline?.name, 'Turkish Airlines');
    });

    test('reports an unknown airline prefix instead of guessing', () {
      final info = parseBaggageTag('3999000001');
      expect(info?.airline, isNull);
      expect(info?.unknownPrefix, '999');
      expect(info?.typeLabel, 'Transfer');
    });

    for (final input in ['', '123456789', '12345678901', 'ABCDEFGHIJ']) {
      test('returns null for "$input", which is not 10 digits', () => expect(parseBaggageTag(input), isNull));
    }
  });

  group('formatBaggageTag', () {
    test('groups a full tag as type, prefix, serial', () => expect(formatBaggageTag('0057123456'), '0 057 123456'));

    test('formats partial input as the user types', () {
      expect(formatBaggageTag('0'), '0');
      expect(formatBaggageTag('005'), '0 05');
      expect(formatBaggageTag('00571'), '0 057 1');
    });

    test('drops non-digits and anything past 10 digits', () {
      expect(formatBaggageTag('0-057 123456 789'), '0 057 123456');
      expect(formatBaggageTag('abc'), '');
    });
  });
}
