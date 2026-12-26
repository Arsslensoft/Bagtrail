import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/wizard/progress.dart';
import 'package:flutter_test/flutter_test.dart';

const _stamp = '2026-10-13T08:00:00.000Z';
const _bagPhoto = GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: _stamp, sha256: 'ab');

GuardRecord _record(List<BagEvidence> bags, [List<Seal> seals = const []]) =>
    GuardRecord(tripId: 'trip-1', updatedAt: _stamp, bags: bags, seals: seals);

void main() {
  test('picks up at the first step with something left to do', () {
    expect(startingStep(_record([]), ['bag-1']), 0);
    expect(startingStep(_record([const BagEvidence(luggageId: 'bag-1', checked: true)]), ['bag-1']), 1);
    expect(
      startingStep(
        _record([
          const BagEvidence(luggageId: 'bag-1', checked: true, photos: [_bagPhoto]),
        ]),
        ['bag-1'],
      ),
      homeSealStep,
    );
    // A tag number means the traveller is at the desk.
    expect(
      startingStep(
        _record([
          const BagEvidence(luggageId: 'bag-1', checked: true, tagNumber: '0220123456', photos: [_bagPhoto]),
        ]),
        ['bag-1'],
      ),
      deskStep,
    );
    // A bag that has left the trip doesn't count.
    expect(startingStep(_record([const BagEvidence(luggageId: 'gone', checked: true)]), ['bag-1']), 0);
  });

  test('stays on the seal made at home until the traveller leaves it for the desk', () {
    const home = Seal(version: 1, sealedAt: _stamp, manifest: '{"stage":"home"}', sha256: 'cd');
    const bag = BagEvidence(luggageId: 'bag-1', checked: true, photos: [_bagPhoto]);
    expect(startingStep(_record([bag], [home]), ['bag-1']), homeSealStep);

    final left = home.copyWith(supersededAt: _stamp);
    final toDesk = appendEvent(const [], GuardEventType.unsealed, {'version': 1, 'for': 'desk'}, _stamp);
    expect(startingStep(_record([bag], [left]).copyWith(events: toDesk), ['bag-1']), deskStep);

    // Unsealed to change something at home: back to the seal at home.
    final changed = appendEvent(const [], GuardEventType.unsealed, {'version': 1}, _stamp);
    expect(startingStep(_record([bag], [left]).copyWith(events: changed), ['bag-1']), homeSealStep);
  });

  test('goes to sending once sealed, and back to the seal once sent', () {
    const seal = Seal(version: 1, sealedAt: _stamp, manifest: '{}', sha256: 'cd');
    expect(startingStep(_record([], [seal]), []), sendStep);
    expect(startingStep(_record([], [seal.copyWith(sharedAt: _stamp)]), []), sealStep);
  });
}
