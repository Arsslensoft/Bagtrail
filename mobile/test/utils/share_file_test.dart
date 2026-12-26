import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fileNameStem', () {
    test('keeps no slash or dot that could lead out of the folder', () {
      expect(fileNameStem('Mum/Dad', 'bag'), 'Mum_Dad');
      expect(fileNameStem('../../etc/passwd', 'bag'), 'etc_passwd');
      expect(fileNameStem('..', 'bag'), 'bag');
    });
  });

  group('exportFileName', () {
    final now = DateTime.utc(2026, 10, 12, 9);

    test('keeps letters and digits, joined by underscores, and adds the date', () {
      expect(exportFileName('Tokyo & Kyoto', 'trip', now: now), 'Tokyo_Kyoto_2026-10-12.json');
    });

    test('falls back when the name has nothing to keep', () {
      expect(exportFileName('  ✈  ', 'trip', now: now), 'trip_2026-10-12.json');
    });
  });
}
