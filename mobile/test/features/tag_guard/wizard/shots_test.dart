import 'package:bagtrail/features/tag_guard/wizard/shots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the shots', () {
    test('ask for no one in the frame: no staff, and people kept out', () {
      for (final info in shots) {
        expect(
          info.hint,
          isNot(matches(RegExp(r'\b(agent|staff|handler|official|officer)s?\b', caseSensitive: false))),
          reason: info.label,
        );
        expect(info.hint, contains('Keep people out of the frame.'), reason: info.label);
      }
    });

    test('film the bag alone', () {
      expect(shotInfo(Shot.video).hint, contains('your bag alone'));
    });
  });
}
