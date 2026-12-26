import 'dart:convert';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

const _stamp = '2026-10-13T08:00:00.000Z';
GuardPhoto _photo(String id) => GuardPhoto(id: id, kind: PhotoKind.bag, takenAt: _stamp, sha256: 'ab' * 32);
final _seal = SealDraft(sealedAt: _stamp, manifest: '{}', sha256: 'cd' * 32);
final _sealJson = {'sealedAt': _stamp, 'manifest': '{}', 'sha256': 'cd' * 32};

List<JsonMap> _json<T>(List<T> items, JsonMap Function(T item) toJson) => items.map(toJson).toList();

JsonMap _bag(BagEvidence bag) => bag.toJson();

Matcher _throwsMessage(String message) => throwsA(isA<GuardRecordError>().having((e) => e.message, 'message', contains(message)));

void main() {
  late RecordStore records;
  late GuardStore store;

  setUp(() {
    records = RecordStore.memory({StorageKeys.tagGuard: '{}'});
    store = GuardStore(records, now: () => testNow);
  });

  GuardRecord read(String tripId) => store.getGuardRecord(tripId);

  group('tag guard store', () {
    test('starts each trip with an empty record', () {
      final record = read('trip-1');
      expect(record.tripId, 'trip-1');
      expect(record.bags, isEmpty);
      expect(record.arrivals, isEmpty);
    });

    test('keeps evidence per bag and per trip', () {
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0220123456'));
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(weightKg: 23.4));
      store.addBagPhoto('trip-1', 'bag-1', _photo('p1'));
      store.addBagPhoto('trip-1', 'bag-1', _photo('p2'));
      store.removeBagPhoto('trip-1', 'bag-1', 'p1');
      store.updateBagEvidence('trip-2', 'bag-9', BagDetails(marks: 'Red'));

      expect(_json(read('trip-1').bags, _bag), [
        {
          'luggageId': 'bag-1',
          'tagNumber': '0220123456',
          'weightKg': 23.4,
          'photos': [_photo('p2').toJson()],
        },
      ]);
      expect([for (final e in read('trip-1').events) e.type], ['details', 'details', 'photo-added', 'photo-added', 'photo-removed']);
      expect(_json(read('trip-2').bags, _bag), [
        {'luggageId': 'bag-9', 'marks': 'Red', 'photos': <Object?>[]},
      ]);
      final saved = jsonDecode(records.get(StorageKeys.tagGuard)!) as Map<String, Object?>;
      expect(((saved['trip-1']! as Map<String, Object?>)['bags']! as List<Object?>), hasLength(1));
    });

    test('refuses changes to a sealed record until it is unsealed', () {
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0220123456'));
      store.addSeal('trip-1', _seal);

      expect(() => store.updateBagEvidence('trip-1', 'bag-1', BagDetails(weightKg: 30)), _throwsMessage('This record is sealed'));
      expect(() => store.addBagPhoto('trip-1', 'bag-1', _photo('p1')), _throwsMessage('This record is sealed'));

      store.unseal('trip-1');
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(weightKg: 30));
      expect(read('trip-1').bags[0].weightKg, 30);
    });

    test('notes when a sealed record was sent', () {
      expect(() => store.markShared('trip-1', 'share-sheet'), _throwsMessage('Seal the record before sending it.'));

      store.addSeal('trip-1', _seal);
      store.markShared('trip-1', 'share-sheet', at: '2026-10-13T08:13:00.000Z');

      expect(currentSeal(read('trip-1'))!.toJson(), {..._sealJson, 'version': 1, 'sharedAt': '2026-10-13T08:13:00.000Z'});
    });

    test('logs carousel checks after sealing', () {
      store.addSeal('trip-1', _seal);
      store.addArrivalCheck('trip-1', const ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.noTag, luggageId: 'bag-1'));
      store.addArrivalCheck('trip-1', const ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));

      expect([for (final a in read('trip-1').arrivals) a.outcome], [ArrivalOutcome.noTag, ArrivalOutcome.match]);
    });

    test('deletes a record and hands back its photo ids', () {
      store.addBagPhoto('trip-1', 'bag-1', _photo('p1'));
      store.addBagPhoto('trip-1', 'bag-2', _photo('p2'));
      store.updateBagEvidence('trip-2', 'bag-9', BagDetails(marks: 'Red'));

      final deleted = store.deleteGuardRecord('trip-1');
      expect(deleted.photoIds, ['p1', 'p2']);
      expect(deleted.videos, isEmpty);
      expect(read('trip-1').bags, isEmpty);
      expect(read('trip-2').bags, hasLength(1));
    });
  });

  group('tag guard store, versions and history', () {
    test('keeps every seal, numbered, when the record is unsealed and sealed again', () {
      store.addSeal('trip-1', _seal);
      store.unseal('trip-1');
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0220123456'));
      store.addSeal('trip-1', SealDraft(sealedAt: _stamp, manifest: '{}', sha256: 'ef' * 32));

      final GuardRecord(:seals, :events) = read('trip-1');
      expect(seals, hasLength(2));
      expect((seals[0].version, seals[0].sha256), (1, 'cd' * 32));
      expect(seals[0].supersededAt, isNotNull);
      expect(seals[1].toJson(), {..._sealJson, 'version': 2, 'sha256': 'ef' * 32});
      expect([for (final e in events) e.type], ['sealed', 'unsealed', 'details', 'sealed']);
      expect(verifyChain(events), (ok: true, brokenAt: null));
      expect(() => store.unseal('trip-2'), _throwsMessage('This record is not sealed.'));
    });

    test('marks the picked bags as checked and the others as not', () {
      store.updateBagEvidence('trip-1', 'bag-3', BagDetails(marks: 'Blue'));
      store.selectBags('trip-1', ['bag-1', 'bag-2']);
      store.selectBags('trip-1', ['bag-2']);

      final record = read('trip-1');
      expect(record.selected, ['bag-2']);
      expect({for (final b in record.bags) b.luggageId: b.checked}, {'bag-1': false, 'bag-2': true, 'bag-3': false});
      expect(record.events.last.type, 'bags');
      expect(record.events.last.data, {
        'selected': ['bag-2'],
      });
    });

    test('writes cleared details into the chain as null', () {
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(weightKg: 23.4, weightFrom: ValueFrom.photo));
      store.updateBagEvidence('trip-1', 'bag-1', BagDetails(weightKg: null, weightFrom: null));

      final record = read('trip-1');
      expect(record.bags[0].toJson().containsKey('weightKg'), isFalse);
      expect(record.events.last.data, {'bag': 'bag-1', 'weightKg': null, 'weightFrom': null});
    });

    test('keeps the desk, videos and closures', () {
      const fix = GeoFix(lat: 1, lon: 2, accuracyM: 30, at: _stamp);
      store.updateDesk('trip-1', desk: '42');
      store.updateDesk('trip-1', location: fix);
      store.updateBagEvidence(
        'trip-1',
        'bag-1',
        BagDetails(
          closure: const Closure(kind: ClosureKind.zipTie, number: 'A123'),
        ),
      );
      final video = GuardVideo(
        id: 'v1',
        takenAt: _stamp,
        sha256: 'aa' * 32,
        mimeType: 'video/webm',
        bytes: 1000,
        durationS: 12.3,
        source: MediaSource.camera,
      );
      store.addBagVideo('trip-1', 'bag-1', video);

      var record = read('trip-1');
      expect(record.desk!.toJson(), {
        'desk': '42',
        'location': {'lat': 1, 'lon': 2, 'accuracyM': 30, 'at': _stamp},
      });
      expect(record.bags[0].closure!.toJson(), {'kind': 'zip-tie', 'number': 'A123'});
      expect(_json(record.bags[0].videos!, (v) => v.toJson()), [video.toJson()]);

      store.removeBagVideo('trip-1', 'bag-1', 'v1');
      record = read('trip-1');
      expect(record.bags[0].videos, isEmpty);
      expect(record.events.last.type, 'video-removed');
      expect(record.events.last.data, {'bag': 'bag-1', 'sha256': video.sha256});
    });

    test('stores this phone’s signature with the seal, or adds it to one that has none', () {
      const signature = SealSignature(signature: 'c2ln', publicKey: 'PEM');
      store.addSeal('trip-1', _seal, signature: signature);
      expect(currentSeal(read('trip-1'))!.signature!.toJson(), {'algorithm': 'Ed25519', 'signature': 'c2ln', 'publicKey': 'PEM'});
      expect([for (final e in read('trip-1').events) e.type], ['sealed']);

      store
        ..unseal('trip-1')
        ..addSeal('trip-1', _seal);
      expect(currentSeal(read('trip-1'))!.signature, isNull);
      store.signSeal('trip-1', 2, signature);
      expect(currentSeal(read('trip-1'))!.signature!.publicKey, 'PEM');
      expect(read('trip-1').events.last.type, 'signed');
      expect(read('trip-1').events.last.data, {'version': 2});
    });

    test('notes who the file went to with no event of its own, and keeps it when it is shared after', () {
      store.addSeal('trip-1', _seal);
      store.markShared('trip-1', 'share-sheet');
      expect(store.noteSentTo('trip-1', 'Maria').events, hasLength(2));
      expect(currentSeal(read('trip-1'))!.sentTo, 'Maria');
      store.markShared('trip-1', 'share-sheet');
      expect(currentSeal(read('trip-1'))!.sentTo, 'Maria');
      expect(read('trip-1').events.last.data, {'version': 1, 'via': 'share-sheet'});
      expect(Seal.fromJson(currentSeal(read('trip-1'))!.toJson())!.sentTo, 'Maria');
    });

    test('adds a photo taken after the airport to a carousel check, in the chain', () {
      store.addArrivalCheck('trip-1', const ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      store.addArrivalPhoto('trip-1', 0, _photo('later-1'));

      final record = read('trip-1');
      expect(record.arrivals.single.laterPhotos!.single.id, 'later-1');
      expect(record.events.last.type, 'arrival-photo-added');
      expect(record.events.last.data, {'bag': 'bag-1', 'check': _stamp, 'kind': 'bag', 'sha256': 'ab' * 32, 'takenAt': _stamp});
      expect(verifyChain(record.events).ok, isTrue);
      expect(() => store.addArrivalPhoto('trip-1', 3, _photo('later-2')), _throwsMessage('That carousel check is gone.'));
      expect(store.deleteGuardRecord('trip-1').photoIds, ['later-1']);
    });

    test('keeps a signed arrival seal once later checks replace it, but not an unsigned one or one of the same checks', () {
      const signed = SealSignature(signature: 'sig', publicKey: 'PEM');
      ArrivalSeal arrivalSeal(String sha, String checks, {SealSignature? signature}) =>
          ArrivalSeal(sealedAt: _stamp, manifest: '{"arrivals":$checks}', sha256: sha, signature: signature);
      store.setArrivalSeal('trip-1', arrivalSeal('a1', '[1]', signature: signed));
      store.setArrivalSeal('trip-1', arrivalSeal('a2', '[1]', signature: signed));
      expect(read('trip-1').earlierArrivalSeals, isNull);

      store.setArrivalSeal('trip-1', arrivalSeal('a3', '[1,2]', signature: signed));
      expect([for (final seal in read('trip-1').earlierArrivalSeals!) seal.sha256], ['a2']);
      store.setArrivalSeal('trip-1', arrivalSeal('a4', '[1,2,3]'));
      expect([for (final seal in read('trip-1').earlierArrivalSeals!) seal.sha256], ['a2', 'a3']);
      expect(read('trip-1').arrivalSeal!.sha256, 'a4');
      expect(read('trip-1').events.last.data, {'sha256': 'a4'});

      store.setArrivalSeal('trip-1', arrivalSeal('a5', '[1,2,3,4]'));
      expect([for (final seal in read('trip-1').earlierArrivalSeals!) seal.sha256], ['a2', 'a3']);
    });

    test('hands back arrival photos and videos when deleting', () {
      store.addBagVideo(
        'trip-1',
        'bag-1',
        GuardVideo(id: 'v1', takenAt: _stamp, sha256: 'aa' * 32, mimeType: 'video/mp4', bytes: 1, source: MediaSource.camera),
      );
      store.addArrivalCheck('trip-1', ArrivalCheck(at: _stamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1', photos: [_photo('a1')]));
      store.logCctvRequest('trip-1', 'email');

      expect(read('trip-1').events.last.type, 'cctv-requested');
      expect(read('trip-1').events.last.data, {'via': 'email'});
      final deleted = store.deleteGuardRecord('trip-1');
      expect(deleted.photoIds, ['a1']);
      expect(deleted.videos, [(id: 'v1', mimeType: 'video/mp4')]);
    });
  });

  group('the Flutter app', () {
    test('rebuilds the record provider when the store writes', () {
      final container = ProviderContainer(overrides: testOverrides());
      addTearDown(container.dispose);
      final seen = <int>[];
      container.listen(guardRecordProvider('trip-1'), (_, record) => seen.add(record.events.length), fireImmediately: true);

      container.read(guardStoreProvider).updateDesk('trip-1', desk: '42');

      expect(container.read(guardRecordProvider('trip-1')).desk?.desk, '42');
      expect(seen, [0, 1]);
    });

    test('BagDetails leaves out what is not given and merges', () {
      final details = BagDetails(weightKg: 20).merge(BagDetails(marks: null));
      expect(details.toJson(), {'weightKg': 20.0, 'marks': null});
      expect(details.keys, ['weightKg', 'marks']);
      expect(BagDetails().isEmpty, isTrue);
    });
  });
}
