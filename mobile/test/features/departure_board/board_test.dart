import 'package:bagtrail/features/departure_board/board.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

final now = DateTime.utc(2026, 10, 13, 6);

/// A flight from Tunis to Paris, leaving [departure] and landing [arrival] (ISO, UTC).
Trip flight({String id = 'trip-1', String departure = '2026-10-13T12:00:00.000Z', String? arrival = '2026-10-13T15:30:00.000Z'}) =>
    makeTrip(
      id: id,
      name: 'Paris',
      change: (t) =>
          t.copyWith(flightNumber: 'TU724', fromAirportCode: 'tun', toAirportCode: 'CDG', departureAt: departure, arrivalAt: arrival),
    );

void main() {
  group('boardState', () {
    final trip = flight();

    test('moves from upcoming to today, boarding, in flight and landed', () {
      expect(boardState(trip, DateTime.utc(2026, 10, 12, 11)), BoardState.upcoming);
      expect(boardState(trip, DateTime.utc(2026, 10, 12, 12)), BoardState.today);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 8, 59)), BoardState.today);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 9)), BoardState.boarding);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 12)), BoardState.inFlight);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 15, 30)), BoardState.landed);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 17, 29)), BoardState.landed);
      expect(boardState(trip, DateTime.utc(2026, 10, 13, 17, 30)), isNull);
    });

    test('goes by a delay the traveller typed in', () {
      final delayed = trip.copyWith(estimatedDepartureAt: '2026-10-13T14:00:00.000Z');
      expect(boardState(delayed, DateTime.utc(2026, 10, 13, 13)), BoardState.boarding);
    });

    test('leaves out trips without a date, and drops one without an arrival once it departs', () {
      expect(boardState(makeTrip(), now), isNull);
      expect(boardState(flight(arrival: null), now), BoardState.today);
      expect(boardState(flight(arrival: null), DateTime.utc(2026, 10, 13, 12)), isNull);
    });
  });

  group('boardSnapshot', () {
    test('is null with no flight ahead', () {
      expect(boardSnapshot([], now), isNull);
      expect(boardSnapshot([makeTrip(), flight(departure: '2026-10-01T12:00:00.000Z', arrival: '2026-10-01T15:00:00.000Z')], now), isNull);
    });

    test('shows the next flight, with its cities, gate, seat and bags', () {
      final trip = flight().copyWith(gate: 'K32', terminal: '2E', estimatedDepartureAt: '2026-10-13T12:40:00.000Z');
      final bags = [
        makeLuggage(
          id: 'bag-1',
          products: [makeProduct()],
          change: (l) => l.copyWith(
            boardingPass: buildBoardingPass(from: 'TUN', to: 'CDG', carrier: 'TU', flight: '0724', seat: '014C'),
          ),
        ),
        makeLuggage(id: 'bag-2'),
        makeLuggage(id: 'bag-3', tripId: 'other', products: [makeProduct()]),
      ];

      final snapshot = boardSnapshot([trip], now, luggages: bags)!;

      expect(snapshot.toJson(), {
        'v': 1,
        'state': 'today',
        'private': false,
        'departure': DateTime.utc(2026, 10, 13, 12, 40).millisecondsSinceEpoch,
        'scheduledDeparture': DateTime.utc(2026, 10, 13, 12).millisecondsSinceEpoch,
        'arrival': DateTime.utc(2026, 10, 13, 15, 30).millisecondsSinceEpoch,
        'url': 'bagtrail://trip/trip-1?homeWidget',
        'tripId': 'trip-1',
        'name': 'Paris',
        'flight': 'TU724',
        'from': 'TUN',
        'to': 'CDG',
        'fromCity': 'Tunis',
        'toCity': 'Paris',
        'gate': 'K32',
        'terminal': '2E',
        'seat': '14C',
        'bags': 2,
        'bagsPacked': 1,
      });
    });

    test("carries the trip's time zones for the widgets to tell its times in, and none for a trip that keeps none", () {
      final zoned = flight().copyWith(departureZone: 'Africa/Tunis', arrivalZone: 'Europe/Paris');
      final json = boardSnapshot([zoned], now)!.toJson();
      expect(json, allOf(containsPair('departureZone', 'Africa/Tunis'), containsPair('arrivalZone', 'Europe/Paris')));
      expect(boardSnapshot([flight()], now)!.toJson().keys, isNot(anyOf(contains('departureZone'), contains('arrivalZone'))));
      // Nor on a private board, where they would tell where the flight goes.
      final private = boardSnapshot([zoned], now, private: true)!.toJson();
      expect(private.keys, isNot(anyOf(contains('departureZone'), contains('arrivalZone'))));
    });

    test('leaves the scheduled time out when there is no delay', () {
      expect(boardSnapshot([flight()], now)!.toJson().containsKey('scheduledDeparture'), isFalse);
    });

    test('picks the flight in the air, then one boarding, then one just landed, then the next', () {
      final landed = flight(id: 'landed', departure: '2026-10-13T02:00:00.000Z', arrival: '2026-10-13T05:00:00.000Z');
      final boarding = flight(id: 'boarding', departure: '2026-10-13T08:00:00.000Z', arrival: '2026-10-13T10:00:00.000Z');
      final inAir = flight(id: 'in-air', departure: '2026-10-13T04:00:00.000Z', arrival: '2026-10-13T07:00:00.000Z');
      final later = flight(id: 'later', departure: '2026-10-20T08:00:00.000Z', arrival: '2026-10-20T10:00:00.000Z');
      final soon = flight(id: 'soon', departure: '2026-10-14T08:00:00.000Z', arrival: '2026-10-14T10:00:00.000Z');

      String? pick(List<Trip> trips) => boardSnapshot(trips, now)?.tripId;
      expect(pick([later, landed, boarding, inAir]), 'in-air');
      expect(pick([later, landed, boarding]), 'boarding');
      expect(pick([later, landed]), 'landed');
      expect(pick([later, soon]), 'soon');
    });

    test('holds the flights after the one it shows, in the order they leave, for the widgets to move on to', () {
      final landed = flight(id: 'landed', departure: '2026-10-13T02:00:00.000Z', arrival: '2026-10-13T05:00:00.000Z');
      final connection = flight(id: 'connection', departure: '2026-10-13T10:00:00.000Z', arrival: '2026-10-13T13:00:00.000Z');
      final back = flight(id: 'back', departure: '2026-10-20T08:00:00.000Z', arrival: '2026-10-20T10:00:00.000Z');
      final gone = flight(id: 'gone', departure: '2026-10-01T08:00:00.000Z', arrival: '2026-10-01T10:00:00.000Z');

      final snapshot = boardSnapshot([back, gone, connection, landed], now)!;

      expect(snapshot.tripId, 'landed');
      expect([for (final f in snapshot.next) (f.tripId, f.state)], [('connection', BoardState.today), ('back', BoardState.upcoming)]);
      final json = snapshot.toJson();
      expect(
        [for (final f in json['next']! as List<Object?>) (f! as Map<String, Object?>)['url']],
        ['bagtrail://trip/connection?homeWidget', 'bagtrail://trip/back?homeWidget'],
      );
      expect((json['next']! as List<Object?>).every((f) => !(f! as Map<String, Object?>).containsKey('next')), isTrue);
    });

    test('holds no more than a few flights after it, and none when there are none', () {
      final trips = [for (var day = 14; day < 20; day++) flight(id: 'day-$day', departure: '2026-10-${day}T08:00:00.000Z', arrival: null)];

      expect([for (final f in boardSnapshot(trips, now)!.next) f.tripId], ['day-15', 'day-16', 'day-17']);
      expect(boardNextFlights, 3);
      expect(boardSnapshot([flight()], now)!.toJson().containsKey('next'), isFalse);
    });

    test('keeps only the countdowns of the flights after it while the app lock is on', () {
      final json = boardSnapshot(
        [flight(), flight(id: 'back', departure: '2026-10-20T08:00:00.000Z', arrival: null)],
        now,
        private: true,
      )!.toJson();
      expect(json['next'], [
        {
          'v': 1,
          'state': 'upcoming',
          'private': true,
          'departure': DateTime.utc(2026, 10, 20, 8).millisecondsSinceEpoch,
          'url': 'bagtrail://trips?homeWidget',
        },
      ]);
    });

    test('keeps only the countdown while the app lock is on', () {
      final trip = flight().copyWith(gate: 'K32');
      final json = boardSnapshot([trip], now, luggages: [makeLuggage()], private: true)!.toJson();
      expect(json, {
        'v': 1,
        'state': 'today',
        'private': true,
        'departure': DateTime.utc(2026, 10, 13, 12).millisecondsSinceEpoch,
        'arrival': DateTime.utc(2026, 10, 13, 15, 30).millisecondsSinceEpoch,
        'url': 'bagtrail://trips?homeWidget',
      });
    });
  });

  group('boardRoute', () {
    test('leads a widget tap to the trip, or to the trips', () {
      expect(boardRoute(boardUrl('trip-1')), '/trips/trip-1');
      expect(boardRoute(boardUrl(null)), '/');
      expect(boardRoute(Uri.parse('bagtrail://trip/a%20b?homeWidget')), '/trips/a%20b');
    });

    test('ignores links that are not ours', () {
      expect(boardRoute(null), isNull);
      expect(boardRoute(Uri.parse('https://example.com/trip/1')), isNull);
      expect(boardRoute(Uri.parse('bagtrail://settings?homeWidget')), isNull);
      expect(boardRoute(Uri.parse('bagtrail://trip?homeWidget')), isNull);
    });
  });
}
