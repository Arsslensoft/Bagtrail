import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/features/tag_guard/cctv.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

const _stamp = '2026-10-13T07:58:00.000Z';

final _trip = makeTrip(
  change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'gru', toAirportCode: 'fra', departureAt: '2026-10-13T10:00:00.000Z'),
);
final _suitcase = makeLuggage(
  id: 'bag-1',
  name: 'Big suitcase',
  change: (l) => l.copyWith(
    boardingPass: buildBoardingPass(name: 'DOE/JANE', pnr: 'XYZ789', from: 'GRU', to: 'FRA', carrier: 'TK', flight: '1883'),
  ),
);
final _duffel = makeLuggage(id: 'bag-2', name: 'Duffel');

final _record = GuardRecord(
  tripId: 'trip-1',
  desk: const DeskInfo(desk: '42'),
  bags: [
    BagEvidence(
      luggageId: 'bag-1',
      checked: true,
      tagNumber: '0220123456',
      photos: [GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: _stamp, sha256: 'ab' * 32)],
    ),
    const BagEvidence(luggageId: 'bag-2', checked: true),
  ],
  seals: [Seal(version: 1, sealedAt: '2026-10-13T08:12:00.000Z', manifest: '{}', sha256: 'cd' * 32)],
  updatedAt: _stamp,
);

void main() {
  group('cctvRequest', () {
    test('names the passenger, flight, desk, time and tags precisely enough to find the footage', () {
      final (:subject, :body) = cctvRequest(_trip, [_suitcase, _duffel], _record);

      expect(subject, 'Request to preserve CCTV and baggage records: flight TK1883 on 2026-10-13');
      expect(body, contains('Passenger: DOE JANE'));
      expect(body, contains('Booking reference: XYZ789'));
      expect(body, contains('Flight: TK1883 from GRU to FRA on 2026-10-13'));
      expect(body, contains('Check-in: desk 42 at GRU, around 2026-10-13 07:58 UTC'));
      // The duffel's stub never came, so only one number.
      expect(body, contains('Bag tag number: 0 220 123456'));
      expect(body, contains('at GRU and FRA for my flight'));
      expect(body, contains('Article 15 of the GDPR'));
      expect(body, contains('fingerprint ${'cd' * 32}'));
      expect(body, isNot(contains('On arrival')));
      expect(body, isNot(matches(RegExp(r'\n{3,}'))));
      expect(body.endsWith('Yours faithfully,\nDOE JANE'), isTrue);
    });

    test("dates the flight by the boarding pass's day in its own year when the trip has no time", () {
      final untimed = makeTrip(
        change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'gru', toAirportCode: 'fra'),
      );
      // Day 078: 19 March in 2027, a year without 29 February. Read in 2000,
      // as the pass's sealed date is, it would be 18 March.
      final bag = _suitcase.copyWith(
        boardingPass: buildBoardingPass(name: 'DOE/JANE', from: 'GRU', to: 'FRA', carrier: 'TK', flight: '1883', julian: '078'),
      );
      final (:subject, :body) = cctvRequest(untimed, [bag], _record, now: DateTime(2027, 3, 10));

      expect(subject, 'Request to preserve CCTV and baggage records: flight TK1883 on Mar 19');
      expect(body, contains('Flight: TK1883 from GRU to FRA on Mar 19'));
    });

    test('times the check-in from the desk, never from photos taken at home', () {
      final home = Seal(version: 1, sealedAt: '2026-10-12T19:00:00.000Z', manifest: '{"stage":"home"}', sha256: 'aa' * 32);
      final atDesk = Seal(version: 2, sealedAt: '2026-10-13T08:12:00.000Z', manifest: '{}', sha256: 'cd' * 32);
      final record = _record.copyWith(
        seals: [
          home.copyWith(supersededAt: '2026-10-13T08:00:00.000Z'),
          atDesk,
        ],
      );
      expect(cctvRequest(_trip, [_suitcase, _duffel], record).body, contains('Check-in: desk 42 at GRU, around 2026-10-13 08:12 UTC'));

      final located = record.copyWith(
        desk: const DeskInfo(
          desk: '42',
          location: GeoFix(lat: -23.43, lon: -46.47, accuracyM: 20, at: '2026-10-13T08:05:00.000Z'),
        ),
      );
      expect(cctvRequest(_trip, [_suitcase, _duffel], located).body, contains('around 2026-10-13 08:05 UTC'));

      // Sealed at home only: no time to give yet.
      final onlyHome = _record.copyWith(seals: [home]);
      expect(cctvRequest(_trip, [_suitcase, _duffel], onlyHome).body, contains('Check-in: desk 42 at GRU\n'));
    });

    test('says what went wrong on arrival, on the day by the clock at the carousel', () {
      final withProblem = _record.copyWith(
        arrivals: [ArrivalCheck(at: isoString(DateTime(2026, 10, 13, 23, 50)), outcome: ArrivalOutcome.notMyBag, luggageId: 'bag-1')],
      );
      expect(
        cctvRequest(_trip, [_suitcase], withProblem).body,
        contains('On arrival at FRA on 2026-10-13, my baggage tag was on a bag that is not mine.'),
      );
    });

    test('dates the flight by the clock where it leaves, not in UTC', () {
      // Late in the evening and just after midnight: one of them falls on another day in UTC, wherever the phone is
      // but on UTC itself.
      for (final departure in [DateTime(2026, 10, 13, 22, 30), DateTime(2026, 10, 13, 0, 30)]) {
        final trip = _trip.copyWith(departureAt: isoString(departure));
        final (:subject, :body) = cctvRequest(trip, [_suitcase], _record);
        expect(subject, endsWith('flight TK1883 on 2026-10-13'), reason: '$departure');
        expect(body, contains('Flight: TK1883 from GRU to FRA on 2026-10-13'));
      }
    });

    test('dates the flight and the carousel by the zones the trip keeps, wherever the phone is', () {
      // Leaving São Paulo at 22:30 on the 13th, landing in Frankfurt at 14:10 on the 14th, both already the
      // next day, or still the same, on a phone in Tokyo.
      final trip = _trip.copyWith(
        departureAt: '2026-10-14T01:30:00.000Z',
        departureZone: 'America/Sao_Paulo',
        arrivalAt: '2026-10-14T12:10:00.000Z',
        arrivalZone: 'Europe/Berlin',
      );
      final withProblem = _record.copyWith(
        arrivals: [const ArrivalCheck(at: '2026-10-14T21:50:00.000Z', outcome: ArrivalOutcome.missing, luggageId: 'bag-1')],
      );

      final (:subject, :body) = cctvRequest(trip, [_suitcase], withProblem, phone: 'Asia/Tokyo');

      expect(subject, endsWith('flight TK1883 on 2026-10-13'));
      expect(body, contains('Flight: TK1883 from GRU to FRA on 2026-10-13'));
      // 23:50 at the carousel in Frankfurt, already the 15th in Tokyo.
      expect(body, contains('On arrival at FRA on 2026-10-14, my bag did not arrive.'));
      // Without zones, by the phone's clock, as before.
      final plain = _trip.copyWith(departureAt: '2026-10-14T01:30:00.000Z');
      expect(cctvRequest(plain, [_suitcase], withProblem, phone: 'Asia/Tokyo').body, contains('on 2026-10-14\n'));
      expect(cctvRequest(plain, [_suitcase], withProblem, phone: 'Asia/Tokyo').body, contains('FRA on 2026-10-15,'));
    });

    test('copes with a trip that has little recorded', () {
      final bare = _record.copyWith(desk: null, seals: const [], bags: const []);
      final (:subject, :body) = cctvRequest(makeTrip(), [_duffel], bare);
      expect(subject, 'Request to preserve CCTV and baggage records');
      expect(body, contains('Check-in: the check-in desk'));
      expect(body, isNot(contains('Bag tag')));
      expect(body, isNot(contains('fingerprint')));
    });
  });
}
