import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/backup/clock.dart';
import 'package:bagtrail/features/backup/records.dart';
import 'package:bagtrail/features/backup/replica.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import 'phones.dart';

final _t0 = DateTime.utc(2026, 10, 15, 8);

DateTime _at(int millis) => DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

const _item = Product(id: '', barcode: '3017620422003', name: 'Nutella', quantity: 1, addedAt: '');

/// The names of every trip on [phone].
List<String> _tripNames(TestPhone phone) => [for (final trip in phone.repo.trips()) trip.name];

/// Every item on [phone], as `bag: name x quantity`.
List<String> _items(TestPhone phone) => [
  for (final bag in phone.repo.luggages())
    for (final p in bag.products) '${bag.name}: ${p.name} x${p.quantity}',
]..sort();

void main() {
  group('last write wins', () {
    /// One case: this phone's copy of trip t1, written at `local` (deleted
    /// when `localDeleted`), and a copy from a backup at `remote`.
    final cases = <({String name, Hlc? local, bool localDeleted, Hlc remote, bool remoteDeleted, String? expected})>[
      (
        name: 'a later write wins',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1001, 0, 'a'),
        remoteDeleted: false,
        expected: 'remote',
      ),
      (
        name: 'an earlier write loses',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(999, 9, 'z'),
        remoteDeleted: false,
        expected: 'local',
      ),
      (
        name: 'in the same millisecond, the higher counter wins',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1000, 1, 'a'),
        remoteDeleted: false,
        expected: 'remote',
      ),
      (
        name: 'on equal times, the higher phone id wins',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1000, 0, 'c'),
        remoteDeleted: false,
        expected: 'remote',
      ),
      (
        name: 'on equal times, the lower phone id loses',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1000, 0, 'a'),
        remoteDeleted: false,
        expected: 'local',
      ),
      (
        name: 'the same write again changes nothing',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1000, 0, 'b'),
        remoteDeleted: false,
        expected: 'local',
      ),
      (
        name: 'a later delete wins',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(1001, 0, 'a'),
        remoteDeleted: true,
        expected: null,
      ),
      (
        name: 'an earlier delete loses',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: false,
        remote: const Hlc(999, 0, 'a'),
        remoteDeleted: true,
        expected: 'local',
      ),
      (
        name: 'a write after a delete brings it back',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: true,
        remote: const Hlc(1001, 0, 'a'),
        remoteDeleted: false,
        expected: 'remote',
      ),
      (
        name: 'a write before a delete stays deleted',
        local: const Hlc(1000, 0, 'b'),
        localDeleted: true,
        remote: const Hlc(999, 0, 'a'),
        remoteDeleted: false,
        expected: null,
      ),
      (
        name: 'a record never seen is added',
        local: null,
        localDeleted: false,
        remote: const Hlc(5, 0, 'a'),
        remoteDeleted: false,
        expected: 'remote',
      ),
    ];

    for (final c in cases) {
      test(c.name, () {
        var wall = _at(0);
        final phone = TestPhone('b', wall: () => wall);
        if (c.local case final local?) {
          wall = _at(local.millis - (c.localDeleted ? 1 : 0));
          phone.repo.saveTrips([makeTrip(id: 't1', name: 'local')]);
          phone.replica.scan();
          if (c.localDeleted) {
            wall = _at(local.millis);
            phone.repo.saveTrips([]);
            phone.replica.scan();
          }
          expect(phone.replica.entries['trip:t1']!.ts, local);
        }
        wall = _at(2000);

        phone.replica.receive([
          BackupRecord('trip:t1', c.remote, c.remoteDeleted ? null : {'trip': makeTrip(id: 't1', name: 'remote').toJson()}),
        ]);

        expect(phone.repo.trips().map((t) => t.name).singleOrNull, c.expected);
        final winner = c.local == null || c.remote > c.local! ? c.remote : c.local!;
        expect(phone.replica.entries['trip:t1']!.ts, winner);
      });
    }

    test('a delete never seen is kept, so an older copy can’t bring the record back', () {
      final phone = TestPhone('b');
      phone.replica.receive([const BackupRecord('trip:t1', Hlc(1000, 0, 'a'), null)]);
      phone.replica.receive([
        BackupRecord('trip:t1', const Hlc(900, 0, 'c'), {'trip': makeTrip(id: 't1').toJson()}),
      ]);

      expect(phone.repo.trips(), isEmpty);
      expect(phone.replica.entries['trip:t1']!.deleted, isTrue);
    });

    test('leaves out what it does not know how to read', () {
      final phone = TestPhone('b');

      final changed = phone.replica.receive([
        BackupRecord('trip:t1', const Hlc(1000, 0, 'a'), {'trip': makeTrip(id: 't1').toJson()}),
        const BackupRecord('device:d1', Hlc(1000, 0, 'a'), {'key': 'k', 'name': 'Pixel'}),
        const BackupRecord('trip:t3', Hlc(1000, 0, 'a'), {'trip': 'not a trip'}),
      ]);

      expect(changed, {'trip:t1'});
      expect(phone.repo.trips().map((t) => t.id), ['t1']);
    });
  });

  group('scan', () {
    test('stamps what is new or changed, and leaves a tombstone for what is gone', () {
      var wall = _t0;
      final phone = TestPhone('a', wall: () => wall);
      phone.repo.saveTrips([makeTrip(id: 't1'), makeTrip(id: 't2')]);

      expect(phone.replica.scan(), isTrue);
      expect(phone.replica.scan(), isFalse);
      final first = phone.replica.entries;

      wall = wall.add(const Duration(seconds: 1));
      phone.repo.saveTrips([makeTrip(id: 't1', name: 'Renamed')]);
      phone.replica.scan();

      final after = phone.replica.entries;
      expect(after['trip:t1']!.ts > first['trip:t1']!.ts, isTrue);
      expect(after['trip:t2']!.deleted, isTrue);
      expect(after['trip:t2']!.seq > first['trip:t2']!.seq, isTrue);
    });

    test('keeps its state in the record store, and picks up from it', () {
      final phone = TestPhone('a');
      phone.repo.saveTrips([makeTrip(id: 't1')]);
      phone.replica.scan();

      final again = Replica(phone.store, node: 'a', wall: () => _t0);

      expect(again.entries.keys, ['trip:t1']);
      expect(again.clock.tick() > phone.replica.entries['trip:t1']!.ts, isTrue);
      expect(again.scan(), isFalse);
    });

    test('a restored record is not stamped again as this phone’s own', () {
      final a = TestPhone('a');
      final b = TestPhone('b');
      a.repo.saveTrips([makeTrip(id: 't1')]);

      send(a, b);

      expect(b.replica.scan(), isFalse);
      expect(b.replica.entries['trip:t1']!.ts, a.replica.entries['trip:t1']!.ts);
    });
  });

  group('between phones, by their backups', () {
    test('a phone that doesn’t know a field, editing the bag, keeps it for the phones that do', () {
      final newer = TestPhone('newer');
      final older = TestPhone('older');
      newer.repo.saveTrips([makeTrip(id: 't1', name: 'Rome')]);
      newer.store.writeJson(StorageKeys.luggages, [
        {...makeLuggage(id: 'bag-1', tripId: 't1', name: 'Case').toJson(), 'sealedAt': 'gate'},
      ]);
      meet(newer, older);

      older.skew = const Duration(minutes: 1);
      older.repo.updateLuggage('bag-1', (bag) => bag.copyWith(name: 'Big case'));
      meet(older, newer);

      final bag = (newer.store.readJson(StorageKeys.luggages)! as List).single as Map<String, Object?>;
      expect(bag, containsPair('name', 'Big case'));
      expect(bag, containsPair('sealedAt', 'gate'));
    });

    test('changes travel through whichever phone is in between, even from a phone whose clock is behind', () {
      // Behind by less than [maxClockAhead]: further, and the others' writes look too far ahead to it.
      final a = TestPhone('a')..skew = const Duration(minutes: -9);
      final b = TestPhone('b');
      final c = TestPhone('c');
      b.repo.saveTrips([makeTrip(id: 'from-b', name: 'From B')]);
      meet(b, c);
      a.repo.saveTrips([makeTrip(id: 'from-a', name: 'From A')]);

      meet(a, b);
      meet(b, c);

      expect(_tripNames(c), unorderedEquals(['From A', 'From B']));
    });

    test('three phones that edit offline end with the same data, in whatever order they meet', () {
      const pairs = [('a', 'b'), ('b', 'c'), ('a', 'c')];
      final orders = [
        for (final first in pairs)
          for (final second in pairs)
            if (second != first)
              for (final third in pairs)
                if (third != first && third != second) [first, second, third, first, second],
      ];
      expect(orders, hasLength(6));

      for (final order in orders) {
        final wall = _t0;
        final phones = {
          for (final name in ['a', 'b', 'c']) name: TestPhone(name, wall: () => wall),
        };
        final [a, b, c] = phones.values.toList();
        // One trip and bag, shared before they go offline.
        a.repo
          ..saveTrips([makeTrip(id: 't1', name: 'Rome')])
          ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1', name: 'Case')]);
        meet(a, b);
        meet(b, c);

        a.skew = const Duration(minutes: 1);
        a.repo.addProduct('bag-1', _item);
        b.skew = const Duration(minutes: 2);
        b.repo
          ..addProduct('bag-1', _item.copyWith(barcode: 'item:socks', name: 'Socks'))
          ..updateTrip('t1', (t) => t.copyWith(name: 'Roma'));
        c.skew = const Duration(minutes: 3);
        c.repo.createLuggage(tripId: 't1', name: 'Backpack', color: '#000000');
        c.repo.updateLuggage('bag-1', (l) => l.copyWith(name: 'Big case'));

        for (final (x, y) in order) {
          meet(phones[x]!, phones[y]!);
        }

        expect(a.snapshot, b.snapshot, reason: '$order');
        expect(b.snapshot, c.snapshot, reason: '$order');
        expect(_tripNames(a), ['Roma']);
        expect(_items(a), ['Big case: Nutella x1', 'Big case: Socks x1']);
        expect(a.repo.luggages().map((l) => l.name), unorderedEquals(['Big case', 'Backpack']));
      }
    });

    test('two phones changing the same item keep the later change, and lose no other item', () {
      final a = TestPhone('a');
      final b = TestPhone('b');
      a.repo
        ..saveTrips([makeTrip(id: 't1')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      final item = a.repo.addProduct('bag-1', _item);
      meet(a, b);

      a.skew = const Duration(minutes: 1);
      a.repo.updateProductQuantity('bag-1', item.id, 4);
      a.repo.addProduct('bag-1', _item.copyWith(barcode: 'item:hat', name: 'Hat'));
      b.skew = const Duration(minutes: 2);
      b.repo.updateProductQuantity('bag-1', item.id, 2);
      b.repo.addProduct('bag-1', _item.copyWith(barcode: 'item:scarf', name: 'Scarf'));
      meet(a, b);

      expect(_items(a), ['Carry-on: Hat x1', 'Carry-on: Nutella x2', 'Carry-on: Scarf x1']);
      expect(a.snapshot, b.snapshot);
    });

    test('undo after a delete another phone already has puts the item back on both', () {
      final a = TestPhone('a');
      final b = TestPhone('b');
      a.repo
        ..saveTrips([makeTrip(id: 't1')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      final item = a.repo.addProduct('bag-1', _item);
      meet(a, b);

      a.skew = const Duration(seconds: 10);
      a.repo.removeProduct('bag-1', item.id);
      meet(a, b);
      expect(_items(b), isEmpty);

      a.skew = const Duration(seconds: 12);
      a.repo.restoreProduct('bag-1', item, index: 0);
      meet(a, b);

      expect(_items(b), ['Carry-on: Nutella x1']);
      expect(b.repo.luggageById('bag-1')!.products.single.id, item.id);
      expect(a.snapshot, b.snapshot);
    });

    test('a phone restored from an old backup doesn’t bring deleted items back', () {
      var wall = _t0;
      final a = TestPhone('a', wall: () => wall);
      a.repo
        ..saveTrips([makeTrip(id: 't1')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      final item = a.repo.addProduct('bag-1', _item);
      final b = TestPhone('b', wall: () => wall);
      meet(a, b);
      // The backup is taken here, with the item and the sync state that names it.
      final backup = {for (final key in b.store.keys) key: b.store.get(key)!};

      wall = wall.add(const Duration(days: 1));
      b.repo.removeProduct('bag-1', item.id);
      meet(a, b);
      expect(_items(a), isEmpty);

      // Restored onto a new phone, which takes in the other phone’s backup.
      wall = wall.add(const Duration(days: 1));
      final restored = TestPhone('r', store: RecordStore.memory(backup), wall: () => wall);
      expect(_items(restored), ['Carry-on: Nutella x1']);
      meet(restored, a);

      expect(_items(a), isEmpty);
      expect(_items(restored), isEmpty);
    });

    test('a deleted trip takes its bags and items away on the other phone too', () {
      final a = TestPhone('a');
      final b = TestPhone('b');
      a.repo
        ..saveTrips([makeTrip(id: 't1'), makeTrip(id: 't2', name: 'Kept')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      a.repo.addProduct('bag-1', _item);
      meet(a, b);

      a.skew = const Duration(minutes: 1);
      a.repo.deleteTrip('t1');
      meet(a, b);

      expect(_tripNames(b), ['Kept']);
      expect(b.repo.luggages(), isEmpty);
      expect(b.replica.entries.entries.where((e) => e.value.deleted).map((e) => e.key), hasLength(3));
    });

    test('moving a bag to another trip deletes it from one and adds it to the other', () {
      final a = TestPhone('a');
      final b = TestPhone('b');
      a.repo
        ..saveTrips([makeTrip(id: 't1'), makeTrip(id: 't2')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      a.repo.addProduct('bag-1', _item);
      meet(a, b);

      a.skew = const Duration(minutes: 1);
      a.repo.updateLuggage('bag-1', (l) => l.copyWith(tripId: 't2'));
      final before = b.replica.clock.last;
      final changes = [
        for (final r in a.replica.records())
          if (r.ts > before) r,
      ];
      meet(a, b);

      expect(
        [for (final r in changes) '${r.id}${r.deleted ? ' (deleted)' : ''}'],
        unorderedEquals([
          'bag:t1/bag-1 (deleted)',
          'bag:t2/bag-1',
          'item:t1/bag-1/${a.repo.luggageById('bag-1')!.products.single.id} (deleted)',
          'item:t2/bag-1/${a.repo.luggageById('bag-1')!.products.single.id}',
        ]),
      );
      // Bags still go before items.
      expect([for (final r in changes) r.id.split(':').first], ['bag', 'bag', 'item', 'item']);
      expect(b.repo.luggageById('bag-1')!.tripId, 't2');
      expect(_items(b), ['Carry-on: Nutella x1']);
    });

    test('a phone more than ten minutes ahead is refused, and nothing in its backup is written or moves the clock', () {
      for (final skew in [const Duration(days: 2), const Duration(hours: 23), const Duration(minutes: 11)]) {
        final a = TestPhone('a')..skew = skew;
        final b = TestPhone('b');
        a.repo.saveTrips([makeTrip(id: 't1')]);
        final clock = b.replica.clock.last;

        expect(() => send(a, b), throwsA(isA<ClockAheadError>()), reason: '$skew');
        expect(b.repo.trips(), isEmpty);
        expect(b.replica.clock.last, clock);
      }

      // A few minutes out, as clocks set from the network never are, still restores.
      final a = TestPhone('a')..skew = const Duration(minutes: 9);
      final b = TestPhone('b');
      a.repo.saveTrips([makeTrip(id: 't1')]);
      send(a, b);
      expect(b.repo.trips(), hasLength(1));
    });

    test('a record whose counter leaves no room is left out, and the clock still ticks into timestamps others read', () {
      final b = TestPhone('b');
      final c = TestPhone('c');
      final ms = _t0.millisecondsSinceEpoch;
      final full = BackupRecord('trip:t1', Hlc(ms, Hlc.maxCounter, 'a'), {'trip': makeTrip(id: 't1', name: 'Full').toJson()});
      final high = BackupRecord('trip:t2', Hlc(ms, maxReceivedCounter, 'a'), {'trip': makeTrip(id: 't2', name: 'High').toJson()});

      b.replica.receive([full, high]);

      expect(_tripNames(b), ['High']);
      expect(b.replica.clock.last.counter, maxReceivedCounter);
      b.repo.saveTrips([...b.repo.trips(), makeTrip(id: 't3', name: 'Mine')]);
      send(b, c);
      expect(_tripNames(c), unorderedEquals(['High', 'Mine']));
      expect(Hlc.tryParse('${b.replica.entries['trip:t3']!.ts}'), b.replica.entries['trip:t3']!.ts);
    });

    test('a record under another spelling of its id is left out, so it can’t take a trip over or turn into a deletion', () {
      final b = TestPhone('b');
      b.repo.saveTrips([makeTrip(id: 'beach', name: 'Beach')]);
      b.replica.scan();
      final later = Hlc(_t0.add(const Duration(minutes: 1)).millisecondsSinceEpoch, 0, 'a');

      final changed = b.replica.receive([
        BackupRecord('trip:%62each', later, {'trip': makeTrip(id: 'beach', name: 'Taken over').toJson()}),
        BackupRecord('trip:be%61ch', later, null),
      ]);

      expect(changed, isEmpty);
      expect(_tripNames(b), ['Beach']);
      expect(b.replica.entries.keys, ['trip:beach']);
      final out = b.replica.records();
      expect([for (final r in out) '${r.id}${r.deleted ? ' (deleted)' : ''}'], ['trip:beach']);
    });

    test('records bigger or deeper than the app writes, or with a photo id that names another file, are left out', () {
      final b = TestPhone('b');
      b.repo
        ..saveTrips([makeTrip(id: 't1')])
        ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
      final ts = Hlc(_t0.millisecondsSinceEpoch, 1, 'a');
      BackupRecord item(String id, JsonMap data) =>
          BackupRecord('${RecordId.item('t1', 'bag-1', id)}', ts, {'name': id, 'barcode': id, ...data});
      Object nest(int levels) => levels == 0 ? 'x' : [nest(levels - 1)];

      b.replica.receive([
        item('huge', {'description': 'x' * (maxRecordLength + 1)}),
        item('deep', {'description': nest(maxRecordDepth + 5)}),
        item('escape', {'photoId': '../../Library/bagtrail/trips_data'}),
        item('photo', {'photoId': '3f1c2b9a-7d4e-4c1b-9a2f-0e5d6c7b8a91'}),
      ]);

      expect(b.repo.luggageById('bag-1')!.products.map((p) => p.name), ['photo']);
    });

    test('a trip takes no new records past the most one may have, but its records still change', () {
      final b = TestPhone('b');
      final ms = _t0.millisecondsSinceEpoch;
      var n = 0;
      Hlc next() => Hlc(ms, ++n, 'a');
      BackupRecord bag(String tripId, int i) =>
          BackupRecord('${RecordId.bag(tripId, 'bag-$i')}', next(), makeLuggage(id: 'bag-$i', tripId: tripId).toJson()..remove('products'));
      BackupRecord item(String tripId, int bagIndex, int i) =>
          BackupRecord('${RecordId.item(tripId, 'bag-$bagIndex', 'item-$i')}', next(), {'name': 'Item $i', 'barcode': '$i', 'quantity': 1});

      // The trip, 199 bags and enough items to fill it, a hundred a bag.
      final full = [
        BackupRecord('trip:t1', next(), {'trip': makeTrip(id: 't1').toJson()}),
        for (var i = 0; i < 199; i++) bag('t1', i),
        for (var i = 0; i < maxRecordsPerTrip - 200; i++) item('t1', i ~/ 100, i),
      ];
      expect(full, hasLength(maxRecordsPerTrip));
      b.replica.receive(full);

      final changed = b.replica.receive([
        item('t1', 0, maxRecordsPerTrip),
        BackupRecord('${RecordId.item('t1', 'bag-0', 'item-0')}', next(), {'name': 'Renamed', 'barcode': '0', 'quantity': 1}),
        BackupRecord('trip:t2', next(), {'trip': makeTrip(id: 't2').toJson()}),
      ]);

      expect(changed, unorderedEquals(['item:t1/bag-0/item-0', 'trip:t2']));
      expect(b.replica.entries.keys.where((id) => id != 'trip:t2'), hasLength(maxRecordsPerTrip));
    });
  });

  group('locked', () {
    late Directory dir;
    final cipher = StorageCipher(List.generate(dataKeyBytes, (i) => i * 3));

    setUp(() async => dir = await Directory.systemTemp.createTemp('backup-locked'));
    tearDown(() async => dir.delete(recursive: true));

    test('records sealed by the app lock never read as deleted', () async {
      final phone = TestPhone('a', store: await RecordStore.open(dir));
      phone.repo.saveTrips([makeTrip(id: 't1')]);
      phone.replica.scan();
      await phone.store.rewriteAll(cipher);
      await phone.store.flush();

      // The app starts again, locked: the trips are sealed and read as none.
      final locked = await RecordStore.open(dir);
      final replica = Replica(locked, node: 'a');
      expect(locked.hasSealed, isTrue);
      expect(locked.get(StorageKeys.trips), isNull);

      expect(replica.scan, throwsA(isA<RecordsLockedError>()));
      expect(() => replica.records(), throwsA(isA<RecordsLockedError>()));
      expect(() => replica.receive(const []), throwsA(isA<RecordsLockedError>()));

      await locked.unlock(cipher);
      final open = Replica(locked, node: 'a');
      final records = open.records();
      expect(records.map((r) => (r.id, r.deleted)), [('trip:t1', false)]);
      expect(jsonEncode(records.single.data!['trip']), jsonEncode(makeTrip(id: 't1').toJson()));
    });
  });
}
