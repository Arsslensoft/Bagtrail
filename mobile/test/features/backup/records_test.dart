import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/backup/records.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

void main() {
  group('RecordId', () {
    test('names the trip a record belongs to, and reads back what it writes', () {
      final ids = [RecordId.trip('t/1'), RecordId.bag('t1', 'b 1'), RecordId.item('t1', 'b1', 'p:1')];
      for (final id in ids) {
        expect(RecordId.tryParse('$id'), id);
      }
      expect([for (final id in ids) id.tripId], ['t/1', 't1', 't1']);
      expect('${RecordId.item('t1', 'b1', 'p1')}', 'item:t1/b1/p1');
    });

    test('refuses what is not an id', () {
      for (final text in [
        '',
        'trip',
        'nope:1',
        'device:d1',
        'group:t1',
        'bag:t1',
        'item:t1/b1',
        'trip:',
        'bag:t1/',
        'trip:%ED%A0%80',
        'trip:%zz',
      ]) {
        expect(RecordId.tryParse(text), isNull, reason: text);
      }
    });

    test('takes an id only as it writes it, so no record has two names', () {
      // Each names a record the app writes under another spelling.
      for (final text in ['trip:%62each', 'trip:be%61ch', 'bag:t1/b%2fx', 'item:t1/b1/p:1', 'trip:%7E']) {
        expect(RecordId.tryParse(text), isNull, reason: text);
      }
      for (final text in ['trip:beach', 'bag:t1/b%2Fx', 'item:t1/b1/p%3A1', 'trip:~', 'trip:%C3%A9t%C3%A9']) {
        expect('${RecordId.tryParse(text)}', text);
      }
    });
  });

  group('fitsRecord', () {
    final item = RecordId.item('t1', 'b1', 'p1');

    test('takes what the app writes, an item with its scan’s photo as a data URL included', () {
      final photo = 'data:image/jpeg;base64,${'A' * 80000}';
      expect(fitsRecord(item, {'name': 'Camera', 'photoId': '3f1c2b9a-7d4e-4c1b-9a2f-0e5d6c7b8a91', 'imageUrl': photo}), isTrue);
      expect(fitsRecord(item, {'name': 'Camera'}), isTrue);
      expect(fitsRecord(item, null), isTrue, reason: 'a tombstone');
      expect(fitsRecord(RecordId.trip('t1'), {'trip': makeTrip(id: 't1').toJson()}), isTrue);
    });

    test('refuses a photo id that isn’t one the app makes, which would name another file', () {
      for (final photo in ['../../Library/bagtrail/trips_data.json', '..', 'a/b', '', 'not-a-uuid', 12]) {
        expect(fitsRecord(item, {'name': 'Camera', 'photoId': photo}), isFalse, reason: '$photo');
      }
      // A bag's photo id is no one's file name.
      expect(fitsRecord(RecordId.bag('t1', 'b1'), {'photoId': '../x'}), isTrue);
    });

    test('refuses a record bigger or deeper than any the app writes', () {
      expect(fitsRecord(item, {'name': 'x' * (maxRecordLength + 1)}), isFalse);
      Object nest(int levels) => levels == 0 ? 'bottom' : [nest(levels - 1)];
      // The record itself is the first level.
      expect(fitsRecord(item, {'name': nest(maxRecordDepth - 1)}), isTrue);
      expect(fitsRecord(item, {'name': nest(maxRecordDepth)}), isFalse);
    });
  });

  test('fingerprint is the same whatever the order of the keys', () {
    expect(
      fingerprint({
        'a': 1,
        'b': [
          {'x': 1, 'y': 2},
        ],
      }),
      fingerprint({
        'b': [
          {'y': 2, 'x': 1},
        ],
        'a': 1,
      }),
    );
    expect(fingerprint({'a': 1}), isNot(fingerprint({'a': 2})));
  });

  group('LocalRecords', () {
    late RecordStore store;
    late LocalRecords local;

    setUp(() {
      store = RecordStore.memory();
      local = LocalRecords(store);
    });

    test('reads a trip with its lists, a bag without its items, and each item', () {
      final trip = makeTrip();
      final item = makeProduct(id: 'p1');
      store
        ..writeJson(StorageKeys.trips, [trip.toJson()])
        ..writeJson(StorageKeys.luggages, [
          makeLuggage(products: [item]).toJson(),
        ])
        ..writeJson(StorageKeys.packingLists, {
          'trip-1': {'items': <Object?>[], 'updatedAt': stamp},
        })
        ..writeJson(StorageKeys.customsChecklist, {
          'trip-1': {'Declare cash': true},
        });

      final records = local.read();

      expect(records.keys, unorderedEquals(['trip:trip-1', 'bag:trip-1/bag-1', 'item:trip-1/bag-1/p1']));
      expect(records['trip:trip-1'], {
        'trip': trip.toJson(),
        'packing': {'items': <Object?>[], 'updatedAt': stamp},
        'customs': {'Declare cash': true},
      });
      expect(records['bag:trip-1/bag-1'], makeLuggage().toJson()..remove('products'));
      expect(records['item:trip-1/bag-1/p1'], item.toJson());
    });

    test('writes trips, bags and items in that order, whatever order they come in', () {
      final placed = local.write({
        'item:t1/b1/p1': makeProduct(id: 'p1').toJson(),
        'bag:t1/b1': makeLuggage(id: 'b1', tripId: 't1').toJson()..remove('products'),
        'trip:t1': {
          'trip': makeTrip(id: 't1').toJson(),
          'returns': {
            'ticked': ['a'],
          },
        },
      });

      expect(placed, hasLength(3));
      expect(local.read().keys, unorderedEquals(['trip:t1', 'bag:t1/b1', 'item:t1/b1/p1']));
      expect(store.readJson(StorageKeys.returnChecks), {
        't1': {
          'ticked': ['a'],
        },
      });
    });

    test("a trip's time zones go in its record, so a change to them is found like any other", () {
      final trip = makeTrip(
        change: (t) => t.copyWith(departureAt: '2026-11-02T01:30:00.000Z', departureZone: 'Asia/Tokyo'),
      );
      store.writeJson(StorageKeys.trips, [trip.toJson()]);
      final before = local.read()['trip:trip-1'];
      expect(before!['trip'], containsPair('departureZone', 'Asia/Tokyo'));

      store.writeJson(StorageKeys.trips, [trip.copyWith(departureZone: 'Europe/Paris', arrivalZone: 'Asia/Tokyo').toJson()]);
      final after = local.read()['trip:trip-1'];
      expect(fingerprint(after), isNot(fingerprint(before)));

      // And a change to them from a backup is written back.
      local.write({
        'trip:trip-1': {'trip': trip.copyWith(arrivalZone: 'America/Sao_Paulo').toJson()},
      });
      expect(Trip.fromJson(asMap(asList(store.readJson(StorageKeys.trips)).single)!).arrivalZone, 'America/Sao_Paulo');
    });

    test('keeps fields it does not know, and leaves out a bag or item it has nowhere to put', () {
      final placed = local.write({
        'trip:t1': {
          'trip': {...makeTrip(id: 't1').toJson(), 'futureField': 7},
        },
        'bag:gone/b1': makeLuggage(id: 'b1', tripId: 'gone').toJson(),
        'item:t1/missing/p1': makeProduct(id: 'p1').toJson(),
        'item:t1/missing/p2': null,
      });

      expect(placed, unorderedEquals(['trip:t1', 'item:t1/missing/p2']));
      expect(local.read()['trip:t1']!['trip'], containsPair('futureField', 7));
      expect(store.readJson(StorageKeys.luggages), isNull);
    });

    test('updates an item in place, and keeps the bag’s items when the bag changes', () {
      store
        ..writeJson(StorageKeys.trips, [makeTrip().toJson()])
        ..writeJson(StorageKeys.luggages, [
          makeLuggage(
            products: [
              makeProduct(id: 'p1'),
              makeProduct(id: 'p2', name: 'Socks'),
            ],
          ).toJson(),
        ]);

      local.write({
        'item:trip-1/bag-1/p1': makeProduct(id: 'p1', quantity: 3).toJson(),
        'bag:trip-1/bag-1': makeLuggage(name: 'Big case').toJson()..remove('products'),
      });

      final bag = (store.readJson(StorageKeys.luggages)! as List).single as Map;
      expect(bag['name'], 'Big case');
      expect([for (final p in bag['products'] as List) (p as Map)['id']], ['p1', 'p2']);
      expect(((bag['products'] as List).first as Map)['quantity'], 3);
    });

    test('deleting a trip takes its lists and its bags with it', () {
      store
        ..writeJson(StorageKeys.trips, [makeTrip().toJson(), makeTrip(id: 'trip-2').toJson()])
        ..writeJson(StorageKeys.luggages, [makeLuggage().toJson(), makeLuggage(id: 'bag-2', tripId: 'trip-2').toJson()])
        ..writeJson(StorageKeys.customsChecklist, {
          'trip-1': {'Declare cash': true},
          'trip-2': {'Declare food': true},
        });

      local.write({'trip:trip-1': null});

      expect(local.read().keys, unorderedEquals(['trip:trip-2', 'bag:trip-2/bag-2']));
      expect(store.readJson(StorageKeys.customsChecklist), {
        'trip-2': {'Declare food': true},
      });
    });
  });
}
