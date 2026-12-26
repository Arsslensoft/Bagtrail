import 'package:bagtrail/features/tag_guard/checks.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/wizard/details.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fixtures.dart';

RecordedBag _bag(BagEvidence evidence) => RecordedBag(luggage: makeLuggage(), evidence: evidence);

void main() {
  group('parseWeight', () {
    test('reads a comma or a point, to one decimal', () {
      expect(parseWeight('23,5'), 23.5);
      expect(parseWeight(' 23.46 '), 23.5);
      expect(parseWeight('20'), 20);
      expect(parseWeight('.5'), 0.5);
      expect(parseWeight('1e1'), 10);
    });

    test('is null for an empty field and NaN for nonsense', () {
      expect(parseWeight('  '), isNull);
      for (final text in ['abc', '0', '-3', '101', '1,2,3', 'Infinity']) {
        expect(parseWeight(text), isNaN, reason: text);
      }
    });
  });

  group('detailChanges', () {
    const saved = BagEvidence(
      luggageId: 'bag-1',
      homeWeightKg: 20,
      marks: 'Red ribbon',
      closure: Closure(kind: ClosureKind.zipTie, number: 'A1'),
    );

    test('starts the draft from what is saved', () {
      final draft = draftFor(_bag(saved));
      expect((draft.weight, draft.closure, draft.closureNumber, draft.marks), ('20', ClosureKind.zipTie, 'A1', 'Red ribbon'));
      expect(detailChanges(_bag(saved), draft)!.isEmpty, isTrue);
    });

    test('gives only what changed, typed, and clears what was emptied', () {
      final draft = draftFor(_bag(saved)).copyWith(weight: '21,5', closure: null, marks: '  ');
      expect(detailChanges(_bag(saved), draft)!.toJson(), {'homeWeightKg': 21.5, 'closure': null, 'marks': null});

      final cleared = draftFor(_bag(saved)).copyWith(weight: '');
      expect(detailChanges(_bag(saved), cleared)!.toJson(), {'homeWeightKg': null});
    });

    test('notices a new number on the same kind of seal', () {
      final draft = draftFor(_bag(saved)).copyWith(closureNumber: ' A2 ');
      expect(detailChanges(_bag(saved), draft)!.toJson(), {
        'closure': {'kind': 'zip-tie', 'number': 'A2'},
      });
    });

    test('is null when the weight is not a weight', () {
      expect(detailChanges(_bag(saved), draftFor(_bag(saved)).copyWith(weight: 'heavy')), isNull);
    });
  });
}
