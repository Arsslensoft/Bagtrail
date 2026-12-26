import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/backup/backup_file.dart';
import 'package:bagtrail/features/backup/replica.dart';
import 'package:bagtrail/features/packing/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import 'phones.dart';

final _now = DateTime.utc(2026, 10, 26, 9);

const _item = Product(id: '', barcode: 'item:sunscreen', name: 'Sunscreen', quantity: 1, addedAt: '');

Matcher _fails(BackupProblem problem) => throwsA(isA<BackupException>().having((e) => e.problem, 'problem', problem));

void main() {
  test('seals the trips, and opens with the passphrase only', () async {
    final phone = TestPhone('a');
    phone.repo
      ..saveTrips([makeTrip(id: 't1', name: 'Lisbon')])
      ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
    phone.repo.addProduct('bag-1', _item);

    final text = await sealBackup(phone.replica.records(), 'correct horse', now: _now, kdf: BackupKdf.fast);

    expect(text, isNot(contains('Lisbon')));
    expect(text, isNot(contains('Sunscreen')));
    expect(jsonDecode(text), containsPair('app', 'bagtrail-backup'));
    final records = await openBackup(text, 'correct horse');
    expect(records.map((r) => r.id.split(':').first), ['trip', 'bag', 'item']);
    await expectLater(openBackup(text, 'wrong horse!'), _fails(BackupProblem.wrongPassphrase));
  });

  test('refuses a short passphrase, a file that isn’t one, a newer one and a changed one', () async {
    expect(() => sealBackup(const [], 'short', now: _now, kdf: BackupKdf.fast), throwsArgumentError);
    await expectLater(openBackup('{"app":"lo-trip"}', 'whatever!'), _fails(BackupProblem.notABackup));
    await expectLater(openBackup('not json', 'whatever!'), _fails(BackupProblem.notABackup));

    final text = await sealBackup(const [], 'passphrase', now: _now, kdf: BackupKdf.fast);
    final json = jsonDecode(text) as Map<String, Object?>;
    await expectLater(openBackup(jsonEncode({...json, 'v': 2}), 'passphrase'), _fails(BackupProblem.unsupported));
    final data = json['data']! as String;
    final changed = '${data.substring(0, 4)}${data[4] == 'A' ? 'B' : 'A'}${data.substring(5)}';
    await expectLater(openBackup(jsonEncode({...json, 'data': changed}), 'passphrase'), _fails(BackupProblem.wrongPassphrase));
    // A file asking for far more work than the app ever asked for is refused before trying.
    for (final greedy in [
      {'memoryKib': 1 << 24},
      {'memoryKib': 1 << 20},
      {'memoryKib': 65 * 1024},
      {'iterations': 16},
      {'parallelism': 8},
      {'iterations': 0},
    ]) {
      final file = {
        ...json,
        'kdf': {...json['kdf']! as Map<String, Object?>, ...greedy},
      };
      await expectLater(openBackup(jsonEncode(file), 'passphrase'), _fails(BackupProblem.unsupported), reason: '$greedy');
    }
  });

  test('every setting the app has written a backup with is within the limits', () {
    const written = BackupKdf();
    expect(written.memoryKib, lessThanOrEqualTo(BackupKdf.maxMemoryKib));
    expect(written.iterations, lessThanOrEqualTo(BackupKdf.maxIterations));
    expect(written.parallelism, lessThanOrEqualTo(BackupKdf.maxParallelism));
  });

  test('restored onto another phone, it merges: newer changes stay and deleted items stay gone', () async {
    final a = TestPhone('a');
    a.repo
      ..saveTrips([makeTrip(id: 't1', name: 'Lisbon')])
      ..saveLuggages([makeLuggage(id: 'bag-1', tripId: 't1')]);
    final kept = a.repo.addProduct('bag-1', _item);
    final gone = a.repo.addProduct('bag-1', _item.copyWith(barcode: 'item:hat', name: 'Hat'));
    // Seen before it went, as by an earlier backup, so its delete is kept.
    a.replica.scan();
    a.skew = const Duration(minutes: 1);
    a.repo.removeProduct('bag-1', gone.id);
    final text = await sealBackup(a.replica.records(), 'passphrase', now: _now, kdf: BackupKdf.fast);

    // A phone that had the trip, with the hat still in, and a newer name.
    final b = TestPhone('b');
    send(TestPhone('a', store: RecordStore.memory({for (final key in a.store.keys) key: a.store.get(key)!}))..skew = Duration.zero, b);
    b.skew = const Duration(hours: 1);
    b.repo.updateTrip('t1', (t) => t.copyWith(name: 'Lisboa'));

    final result = restoreBackup(b.replica, await openBackup(text, 'passphrase'));

    expect([result.trips, result.bags, result.items], [1, 1, 1]);
    expect(b.repo.trips().single.name, 'Lisboa');
    expect(b.repo.luggageById('bag-1')!.products.map((p) => p.id), [kept.id]);

    // And onto a new phone, everything comes.
    final fresh = Replica(RecordStore.memory());
    final into = restoreBackup(fresh, await openBackup(text, 'passphrase'));
    expect(into.changed, 4, reason: 'the trip, the bag, the item and the hat’s tombstone');
    expect(
      fresh.records().where((r) => !r.deleted).map((r) => r.id),
      unorderedEquals(['trip:t1', 'bag:t1/bag-1', 'item:t1/bag-1/${kept.id}']),
    );
  });

  group('a backup file kept from 1 October 2026', () {
    // test/fixtures/backup/backup.json, made with the usual settings: files
    // travellers keep must open in every later version. The trip t3 and a
    // hat in bag-1 had been deleted before.
    final file = File('test/fixtures/backup/backup.json').readAsStringSync();
    const passphrase = 'beach holiday';

    test('restores whole onto a new phone', () async {
      final phone = TestPhone('local');

      final result = restoreBackup(phone.replica, await openBackup(file, passphrase));

      expect([result.trips, result.bags, result.items], [2, 3, 2]);
      expect(phone.repo.trips().map((t) => t.name), ['Summer in Lisbon', 'Weekend in Rome']);
      expect(phone.repo.trips().first.toAirportCode, 'LIS');
      expect(
        phone.repo.luggages().map((l) => (l.tripId, l.name)),
        unorderedEquals([('t1', 'Case'), ('t1', 'Backpack'), ('t2', 'Carry-on')]),
      );
      final bag = phone.repo.luggageById('bag-1')!;
      expect([bag.kind, bag.baggageTag], [LuggageKind.checked, '0220123456']);
      expect(bag.products.map((p) => (p.name, p.quantity)), [('Sunscreen', 2)]);
      final item = phone.repo.luggageById('bag-3')!.products.single;
      expect([item.name, item.brand, item.photoId], ['Nutella', 'Ferrero', '3f1c2b9a-7d4e-4c1b-9a2f-0e5d6c7b8a91']);
      expect(PackingStore(phone.store).getPackingList('t1').items.map((i) => (i.name, i.ticked)), [('Swimsuit', true)]);
      expect(phone.store.readJson(StorageKeys.customsChecklist), {
        't1': {'Declare the cheese': true},
      });
      expect(phone.store.readJson(StorageKeys.returnChecks), {
        't1': {
          'ticked': ['item:sunscreen'],
          'leaving': ['item:hat'],
        },
      });
      // What was deleted then stays deleted.
      expect(phone.replica.entries.entries.where((e) => e.value.deleted).map((e) => e.key.split(':').first), ['trip', 'bag', 'item']);

      expect(restoreBackup(phone.replica, await openBackup(file, passphrase)).changed, 0, reason: 'nothing new the second time');
    });

    test('doesn’t open with another passphrase', () async {
      await expectLater(openBackup(file, 'beach holidays'), _fails(BackupProblem.wrongPassphrase));
    });
  });
}
