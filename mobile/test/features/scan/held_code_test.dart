import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:flutter_test/flutter_test.dart';

const _nutella = '3017620422003';

void main() {
  final start = DateTime.utc(2026, 12, 27, 10);
  DateTime at(int milliseconds) => start.add(Duration(milliseconds: milliseconds));

  group('HeldCode', () {
    test('counts a code once however long it is held in view', () {
      final held = HeldCode();

      final counted = [for (var ms = 0; ms <= 10000; ms += 250) held.isHeld(_nutella, at(ms))].where((repeat) => !repeat);
      expect(counted, hasLength(1));
    });

    test('counts it again once it was out of view for the cooldown', () {
      final held = HeldCode();

      expect(held.isHeld(_nutella, at(0)), isFalse);
      expect(held.isHeld(_nutella, at(1500)), isTrue);
      expect(held.isHeld(_nutella, at(3400)), isTrue);
      expect(held.isHeld(_nutella, at(5400)), isFalse);
    });

    test('counts another code at once', () {
      final held = HeldCode();

      expect(held.isHeld(_nutella, at(0)), isFalse);
      expect(held.isHeld('5449000000996', at(100)), isFalse);
      expect(held.isHeld(_nutella, at(200)), isFalse);
    });
  });
}
