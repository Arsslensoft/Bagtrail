import 'package:bagtrail/features/tag_guard/checks.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

const _stamp = '2026-10-13T08:00:00.000Z';
final _bagPhoto = GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: _stamp, sha256: 'ab' * 32);
final _tagPhoto = GuardPhoto(id: 'p2', kind: PhotoKind.tag, takenAt: _stamp, sha256: 'ab' * 32);

final _suitcase = makeLuggage(id: 'bag-1', name: 'Big suitcase');
final _duffel = makeLuggage(id: 'bag-2', name: 'Duffel');
final _backpack = makeLuggage(id: 'bag-3', name: 'Backpack');

GuardRecord _recordWith(List<BagEvidence> bags) => GuardRecord(tripId: 'trip-1', bags: bags, updatedAt: _stamp);

List<String> _names(List<RecordedBag> bags) => [for (final bag in bags) bag.luggage.name];

Matcher _warning({String? id, required WarningLevel level, required String message}) => isA<GuardWarning>()
    .having((w) => w.level, 'level', level)
    .having((w) => w.message, 'message', contains(message))
    .having((w) => w.id, 'id', id ?? anything);

void main() {
  group('checkedBags', () {
    test('keeps bags with a tag number, in trip order', () {
      final record = _recordWith([
        const BagEvidence(luggageId: 'bag-2', tagNumber: '0220000002'),
        BagEvidence(luggageId: 'bag-3', photos: [_bagPhoto]),
        const BagEvidence(luggageId: 'bag-1', tagNumber: '0220000001'),
      ]);

      expect(_names(checkedBags([_suitcase, _duffel, _backpack], record)), ['Big suitcase', 'Duffel']);
    });

    test('ignores evidence for a bag that has left the trip', () {
      expect(checkedBags([_suitcase], _recordWith([const BagEvidence(luggageId: 'gone', tagNumber: '0220000001')])), isEmpty);
    });
  });

  group('tripCarrier', () {
    test('prefers the boarding pass', () {
      final withPass = makeLuggage(
        change: (l) => l.copyWith(boardingPass: buildBoardingPass(carrier: 'AC')),
      );
      expect(tripCarrier(makeTrip(change: (t) => t.copyWith(flightNumber: 'TK1883')), [withPass]), 'AC');
    });

    test('falls back to the flight number', () {
      expect(tripCarrier(makeTrip(change: (t) => t.copyWith(flightNumber: 'tk 1883')), [_suitcase]), 'TK');
      expect(tripCarrier(makeTrip(change: (t) => t.copyWith(flightNumber: '6E 22')), [_suitcase]), '6E');
      expect(tripCarrier(makeTrip(), [_suitcase]), isNull);
    });
  });

  group('runChecks', () {
    test('flags two bags sharing a tag number', () {
      final record = _recordWith([
        const BagEvidence(luggageId: 'bag-1', tagNumber: '0220123456'),
        const BagEvidence(luggageId: 'bag-2', tagNumber: '0220123456'),
      ]);

      expect(runChecks(makeTrip(), [_suitcase, _duffel], record), [
        _warning(level: WarningLevel.error, message: 'Big suitcase and Duffel have the same tag number, 0 220 123456'),
      ]);
    });

    test('warns when the tag comes from another airline than the flight', () {
      final record = _recordWith([const BagEvidence(luggageId: 'bag-1', tagNumber: '0220123456')]);
      final withPass = _suitcase.copyWith(boardingPass: buildBoardingPass(carrier: 'AC'));

      expect(runChecks(makeTrip(), [withPass], record), [
        _warning(level: WarningLevel.warning, message: 'was issued by Turkish Airlines (TK), but you fly with AC'),
      ]);
      expect(runChecks(makeTrip(change: (t) => t.copyWith(flightNumber: 'LH400')), [_suitcase], record), hasLength(1));
    });

    test('stays quiet when the airline matches or is not known', () {
      final tk = makeTrip(change: (t) => t.copyWith(flightNumber: 'TK1883'));
      expect(runChecks(tk, [_suitcase], _recordWith([const BagEvidence(luggageId: 'bag-1', tagNumber: '0220123456')])), isEmpty);
      // 999 is not in the airline table.
      expect(runChecks(tk, [_suitcase], _recordWith([const BagEvidence(luggageId: 'bag-1', tagNumber: '0999123456')])), isEmpty);
    });

    test('flags a crew or courier tag on a passenger bag', () {
      final record = _recordWith([const BagEvidence(luggageId: 'bag-1', tagNumber: '4220123456')]);

      expect(runChecks(makeTrip(change: (t) => t.copyWith(flightNumber: 'TK1883')), [_suitcase], record), [
        _warning(level: WarningLevel.warning, message: 'marked as crew baggage'),
      ]);
    });
  });

  group('sealBlockers and sealSuggestions', () {
    test('needs at least one checked bag', () {
      expect(sealBlockers([_suitcase], _recordWith([])), ['Pick the bags you are checking in.']);
    });

    test('needs a photo of every checked bag', () {
      final record = _recordWith([
        BagEvidence(luggageId: 'bag-1', tagNumber: '0220000001', photos: [_bagPhoto]),
        BagEvidence(luggageId: 'bag-2', tagNumber: '0220000002', photos: [_tagPhoto]),
      ]);

      expect(sealBlockers([_suitcase, _duffel], record), ['Take a photo of Duffel.']);
    });

    test('suggests the weight and the desk, and never a photo at the airport', () {
      final record = _recordWith([
        BagEvidence(luggageId: 'bag-1', tagNumber: '0220000001', weightKg: 20, photos: [_bagPhoto, _tagPhoto]),
        BagEvidence(luggageId: 'bag-2', tagNumber: '0220000002', photos: [_bagPhoto]),
      ]);

      expect(sealBlockers([_suitcase, _duffel], record), isEmpty);
      expect(sealSuggestions([_suitcase, _duffel], record), [
        'Note the weight on the desk scale for Duffel.',
        'Note the check-in desk number.',
      ]);
    });

    test('suggests at home the packed bag, a numbered seal and its photo', () {
      final record = _recordWith([
        BagEvidence(
          luggageId: 'bag-1',
          checked: true,
          photos: [_bagPhoto],
          closure: const Closure(kind: ClosureKind.zipTie, number: 'A1'),
        ),
        BagEvidence(luggageId: 'bag-2', checked: true, photos: [_bagPhoto]),
      ]);

      expect(homeSuggestions([_suitcase, _duffel], record), [
        'Photograph Big suitcase open and packed, before you close it.',
        'Photograph the seal on Big suitcase, with its number readable.',
        'Photograph Duffel open and packed, before you close it.',
        'Close Duffel with a numbered zip tie, tape or lock.',
      ]);
    });
  });

  group('at the carousel', () {
    final record = _recordWith([const BagEvidence(luggageId: 'bag-1', tagNumber: '0220123456')]).copyWith(
      arrivals: const [
        ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.noTag, luggageId: 'bag-1'),
        ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.notYours, scannedTag: '0220999999'),
        ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'),
      ],
    );

    test('finds the bag a scanned tag belongs to', () {
      expect(findBagByTag([_suitcase], record, '0 220 123456')?.luggage.name, 'Big suitcase');
      expect(findBagByTag([_suitcase], record, '0220999999'), isNull);
    });

    test("reports a bag's latest check", () {
      expect(lastArrivalFor(record, 'bag-1')?.outcome, ArrivalOutcome.match);
      expect(lastArrivalFor(record, 'bag-2'), isNull);
    });
  });

  group('permissive check-in', () {
    test('counts picked bags as checked even before their claim stub', () {
      final record = _recordWith([
        BagEvidence(luggageId: 'bag-1', checked: true, photos: [_bagPhoto]),
        const BagEvidence(luggageId: 'bag-2', checked: false, tagNumber: '0220000002'),
        BagEvidence(luggageId: 'bag-3', tagNumber: '0220000003', photos: [_bagPhoto]),
      ]);

      expect(isChecked(const BagEvidence(luggageId: 'x')), isFalse);
      expect(_names(checkedBags([_suitcase, _duffel, _backpack], record)), ['Big suitcase', 'Backpack']);
      expect(_names(taggedBags([_suitcase, _duffel, _backpack], record)), ['Backpack']);
    });

    test('seals without tag numbers and suggests adding them later', () {
      final record = _recordWith([
        BagEvidence(luggageId: 'bag-1', checked: true, weightKg: 20, photos: [_bagPhoto, _tagPhoto]),
      ]).copyWith(desk: const DeskInfo(desk: '12'));

      expect(sealBlockers([_suitcase], record), isEmpty);
      expect(sealSuggestions([_suitcase], record), ['Add the tag number for Big suitcase when you get the claim stub.']);
    });

    test('only matches carousel scans against bags that have a tag number', () {
      final record = _recordWith([const BagEvidence(luggageId: 'bag-1', checked: true)]);
      expect(findBagByTag([_suitcase], record, ''), isNull);
    });

    test('warns when the phone was far from the departure airport', () {
      final record = _recordWith([const BagEvidence(luggageId: 'bag-1', checked: true)]);

      expect(runChecks(makeTrip(), [_suitcase], record, const AirportDistance(code: 'JNB', km: 4)), isEmpty);
      expect(runChecks(makeTrip(), [_suitcase], record, const AirportDistance(code: 'JNB', km: 42.4)), [
        _warning(id: 'location', level: WarningLevel.warning, message: 'about 42 km from JNB'),
      ]);
    });
  });
}
