import 'package:bagtrail/features/tag_guard/checks.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/wizard/stubs.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fixtures.dart';

RecordedBag _bag(String id, [String? tag]) => RecordedBag(
  luggage: makeLuggage(id: id),
  evidence: BagEvidence(luggageId: id, checked: true, tagNumber: tag),
);

void main() {
  test('matches a stub to the bag with its number, else the only bag without one', () {
    final bags = [_bag('a', '0220000001'), _bag('b')];
    expect(bagForStub(bags, '0220000001')?.bag.luggage.id, 'a');
    expect(bagForStub(bags, '0220000001')?.known, isTrue);
    expect(bagForStub(bags, '0220000009')?.bag.luggage.id, 'b');
    expect(bagForStub(bags, '0220000009')?.known, isFalse);
  });

  test('lets the traveller pick when more than one bag is waiting', () {
    expect(bagForStub([_bag('a'), _bag('b')], '0220000009'), isNull);
  });
}
