import 'dart:convert';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/return_check/return_check.dart';
import 'package:bagtrail/features/return_check/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

const _none = ReturnMarks();

final _outBags = [
  makeLuggage(
    id: 'out-1',
    name: 'Suitcase',
    products: [
      makeProduct(id: 'charger', barcode: 'item:phone charger', name: 'Phone charger'),
      makeProduct(id: 'socks', barcode: 'item:socks', name: 'Socks', quantity: 4),
      makeProduct(id: 'cream', barcode: '400', name: 'Sun cream'),
      makeProduct(id: 'gift', barcode: 'item:chocolates', name: 'Chocolates for Ana'),
    ],
  ),
];

Trip _trip(
  String id, {
  String name = 'Summer in Lisbon',
  TripDirection? direction,
  String? from,
  String? to,
  String? departureAt,
  String? outboundTripId,
}) => makeTrip(
  id: id,
  name: name,
  change: (t) =>
      t.copyWith(direction: direction, fromAirportCode: from, toAirportCode: to, departureAt: departureAt, outboundTripId: outboundTripId),
);

void main() {
  group('compareTrips', () {
    test('finds each outbound item in the return bags', () {
      final back = [
        makeLuggage(
          id: 'back-1',
          name: 'Suitcase back',
          products: [
            makeProduct(id: 'b-charger', barcode: 'item:phone charger', name: 'Phone charger'),
            makeProduct(id: 'b-socks', barcode: 'item:socks', name: 'Socks', quantity: 3),
            makeProduct(id: 'b-wine', barcode: '560', name: 'Port wine'),
          ],
        ),
      ];

      final check = compareTrips(_outBags, back, _none);

      expect(
        [
          for (final l in check.lines) [l.item.name, l.status, l.packed, l.packedIn],
        ],
        [
          [
            'Phone charger',
            ReturnStatus.packed,
            1,
            ['Suitcase back'],
          ],
          [
            'Socks',
            ReturnStatus.missing,
            3,
            ['Suitcase back'],
          ],
          ['Sun cream', ReturnStatus.missing, 0, <String>[]],
          ['Chocolates for Ana', ReturnStatus.missing, 0, <String>[]],
        ],
      );
      expect(check.missing, 3);
      expect([for (final e in check.extra) e.product.name], ['Port wine']);
    });

    test('counts items ticked by hand or left on purpose as done', () {
      final check = compareTrips(_outBags, [], const ReturnMarks(ticked: ['sun cream'], leaving: ['chocolate for ana']));

      expect(
        [for (final l in check.lines) l.status],
        [ReturnStatus.missing, ReturnStatus.missing, ReturnStatus.ticked, ReturnStatus.leaving],
      );
      expect(check.missing, 2);
    });

    test('calls an item packed once the bags hold it, whatever its marks', () {
      final back = [
        makeLuggage(
          id: 'back-1',
          products: [makeProduct(barcode: '400', name: 'Sunscreen')],
        ),
      ];
      final check = compareTrips(_outBags, back, const ReturnMarks(leaving: ['sun cream']));
      expect(check.lines[2].status, ReturnStatus.packed);
    });
  });

  group('pairing a return trip with its outbound trip', () {
    final out = _trip('out', name: 'To Lisbon', from: 'CDG', to: 'LIS', departureAt: '2026-11-02T08:00:00Z');
    final otherOut = _trip('other', name: 'To Rome', from: 'CDG', to: 'FCO', departureAt: '2026-11-20T08:00:00Z');
    final back = _trip(
      'back',
      name: 'Home',
      direction: TripDirection.incoming,
      from: 'LIS',
      to: 'CDG',
      departureAt: '2026-11-09T18:00:00Z',
    );

    test('ranks outgoing trips by route, leaving out those after the return', () {
      final later = _trip('later', from: 'CDG', to: 'LIS', departureAt: '2026-12-01T08:00:00Z');
      expect(
        [
          for (final t in outboundCandidates(back, [otherOut, back, later, out])) t.id,
        ],
        ['out'],
      );
      expect(
        [
          for (final t in outboundCandidates(back.copyWith(departureAt: '2026-12-31T08:00:00Z'), [otherOut, later, out])) t.id,
        ],
        ['later', 'out', 'other'],
      );
    });

    test('uses the trip the traveller picked, else the best route match', () {
      final trips = [out, otherOut, back];
      expect(outboundFor(back.copyWith(departureAt: null), trips)?.id, 'out');
      expect(outboundFor(back.copyWith(outboundTripId: 'other'), trips)?.id, 'other');
      expect(returnTripFor(out, trips)?.id, 'back');
      expect(returnTripFor(otherOut, trips), isNull);
    });

    test('makes no guess without a route match among several trips', () {
      final noRoute = _trip('back', direction: TripDirection.incoming);
      expect(outboundFor(noRoute, [out, otherOut, noRoute]), isNull);
      expect(outboundFor(noRoute, [out, noRoute])?.id, 'out');
      expect(outboundFor(noRoute.copyWith(direction: TripDirection.outgoing), [out, noRoute]), isNull);
    });
  });

  group('planReturnTrip', () {
    test('reverses the route and copies each bag empty', () {
      final store = RecordStore.memory();
      final repo = TripsRepository(store, now: () => testNow);
      final out = makeTrip(
        id: 'out',
        name: 'Lisbon',
        color: '#7FE3B5',
        change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'LIS', flightNumber: 'TP441'),
      );
      repo
        ..saveTrips([out])
        ..saveLuggages([
          for (final bag in _outBags) bag.copyWith(tripId: 'out', kind: LuggageKind.checked, emptyWeightKg: 3.5, baggageTag: '0074123456'),
        ]);

      final back = planReturnTrip(repo, out, repo.luggages());

      expect(
        (back.name, back.color, back.direction, back.fromAirportCode, back.toAirportCode, back.outboundTripId),
        ('Lisbon (return)', '#7FE3B5', TripDirection.incoming, 'LIS', 'CDG', 'out'),
      );
      expect(back.flightNumber, isNull);
      expect(repo.trips(), hasLength(2));
      final copies = repo.luggages().where((l) => l.tripId == back.id).toList();
      expect(copies, hasLength(1));
      expect((copies[0].name, copies[0].kind, copies[0].emptyWeightKg), ('Suitcase', LuggageKind.checked, 3.5));
      expect(copies[0].products, isEmpty);
      expect(copies[0].baggageTag, isNull);
    });
  });

  group('return marks', () {
    late RecordStore records;
    late ReturnCheckStore store;

    setUp(() {
      records = RecordStore.memory();
      TripsRepository(records).saveTrips([makeTrip(id: 'back'), makeTrip(id: 'other')]);
      store = ReturnCheckStore(records);
    });

    test('ticks an item, moves it to the ones left behind and clears it', () {
      store.setReturnMark('back', 'socks', ReturnMark.ticked);
      expect(store.setReturnMark('back', 'hat', ReturnMark.ticked).ticked, ['socks', 'hat']);

      final moved = store.setReturnMark('back', 'socks', ReturnMark.leaving);
      expect(
        [moved.ticked, moved.leaving],
        [
          ['hat'],
          ['socks'],
        ],
      );

      final cleared = store.setReturnMark('back', 'socks', null);
      expect(
        [cleared.ticked, cleared.leaving],
        [
          ['hat'],
          <String>[],
        ],
      );
      expect(store.getReturnMarks('other').ticked, isEmpty);
    });

    test('drops the marks of deleted trips with the next write', () {
      store.setReturnMark('other', 'socks', ReturnMark.ticked);
      TripsRepository(records).saveTrips([makeTrip(id: 'back')]);
      store.setReturnMark('back', 'hat', ReturnMark.leaving);

      expect(jsonDecode(records.get(StorageKeys.returnChecks)!), {
        'back': {
          'ticked': <Object?>[],
          'leaving': ['hat'],
        },
      });
    });
  });
}
