import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  final cipher = StorageCipher(List.generate(dataKeyBytes, (i) => i * 3));
  const plain = {'app_appearance'};

  setUp(() async => dir = await Directory.systemTemp.createTemp('encrypted'));
  tearDown(() async => dir.delete(recursive: true));

  File file(String name) => File('${dir.path}${Platform.pathSeparator}$name');

  group('records', () {
    test('rewriteAll encrypts every record but the plain ones', () async {
      await file('trips_data.json').writeAsString('[{"id":"t1"}]');
      await file('app_appearance.json').writeAsString('{"scheme":"dark"}');
      final store = await RecordStore.open(dir, plainKeys: plain);
      await store.rewriteAll(cipher);

      final trips = await file('trips_data.json').readAsBytes();
      expect(isSealed(trips), isTrue);
      expect(utf8.decode(cipher.open(trips, 'trips_data')), '[{"id":"t1"}]');
      expect(await file('app_appearance.json').readAsString(), '{"scheme":"dark"}');
      expect(await file('trips_data.json.tmp').exists(), isFalse);

      // Written later: encrypted too.
      store.set('luggages_data', '[]');
      await store.flush();
      expect(isSealed(await file('luggages_data.json').readAsBytes()), isTrue);
    });

    test('opened without the key, encrypted records are sealed until unlock', () async {
      await file('trips_data.json').writeAsBytes(cipher.seal(utf8.encode('[{"id":"t1"}]'), 'trips_data'));
      await file('app_appearance.json').writeAsString('{"scheme":"dark"}');
      final store = await RecordStore.open(dir, plainKeys: plain);
      expect(store.hasSealed, isTrue);
      expect(store.get('trips_data'), isNull);
      expect(store.get('app_appearance'), '{"scheme":"dark"}');

      var told = 0;
      store.listen('trips_data', () => told++);
      await store.unlock(cipher);
      expect(store.hasSealed, isFalse);
      expect(store.get('trips_data'), '[{"id":"t1"}]');
      expect(told, 1);
    });

    test('never overwrites a sealed record', () async {
      final sealed = cipher.seal(utf8.encode('[{"id":"t1"}]'), 'trips_data');
      await file('trips_data.json').writeAsBytes(sealed);
      final store = await RecordStore.open(dir, plainKeys: plain);
      store.set('trips_data', '[]');
      await store.flush();
      expect(await file('trips_data.json').readAsBytes(), sealed);
    });

    test('reads a folder left half encrypted, and finishes it', () async {
      await file('trips_data.json').writeAsBytes(cipher.seal(utf8.encode('["t"]'), 'trips_data'));
      await file('luggages_data.json').writeAsString('["l"]');
      final store = await RecordStore.open(dir, plainKeys: plain);
      expect(store.get('luggages_data'), '["l"]');
      await store.unlock(cipher);
      expect(store.get('trips_data'), '["t"]');
      await store.rewriteAll(cipher);
      expect(isSealed(await file('luggages_data.json').readAsBytes()), isTrue);
    });

    test('recovers an encrypted temp file once unlocked', () async {
      await file('trips_data.json.tmp').writeAsBytes(cipher.seal(utf8.encode('["t"]'), 'trips_data'));
      final store = await RecordStore.open(dir, plainKeys: plain);
      expect(store.get('trips_data'), isNull);
      await store.unlock(cipher);
      expect(store.get('trips_data'), '["t"]');
      await store.flush();
      expect(utf8.decode(cipher.open(await file('trips_data.json').readAsBytes(), 'trips_data')), '["t"]');
    });

    test('leaves a record it can’t decrypt untouched', () async {
      final other = StorageCipher(List.filled(dataKeyBytes, 9)).seal(utf8.encode('["t"]'), 'trips_data');
      await file('trips_data.json').writeAsBytes(other);
      final store = await RecordStore.open(dir, plainKeys: plain);
      await store.unlock(cipher);
      expect(store.get('trips_data'), isNull);
      store.set('trips_data', '[]');
      await store.flush();
      expect(await file('trips_data.json').readAsBytes(), other);
    });

    test('rewriteAll without a cipher writes everything plain again', () async {
      await file('trips_data.json').writeAsBytes(cipher.seal(utf8.encode('["t"]'), 'trips_data'));
      final store = await RecordStore.open(dir, plainKeys: plain);
      await store.unlock(cipher);
      await store.rewriteAll(null);
      expect(await file('trips_data.json').readAsString(), '["t"]');
      store.set('luggages_data', '[]');
      await store.flush();
      expect(await file('luggages_data.json').readAsString(), '[]');
    });

    test('tells a record that failed to read or decrypt from one never set', () async {
      await file('trips_data.json').writeAsBytes(cipher.seal(utf8.encode('["t"]'), 'trips_data'));
      await file('luggages_data.json').writeAsBytes([0xff, 0xfe, 0xfd]);
      await file('claim_pack.json').writeAsBytes(StorageCipher(List.filled(dataKeyBytes, 9)).seal(utf8.encode('{}'), 'claim_pack'));
      final store = await RecordStore.open(dir);
      expect(store.get('luggages_data'), isNull);
      expect(store.isUnreadable('luggages_data'), isTrue, reason: 'not text');
      expect(store.isUnreadable('trips_data'), isTrue, reason: 'still sealed');
      expect(store.isUnreadable('never_set'), isFalse);

      await store.unlock(cipher);
      expect(store.isUnreadable('trips_data'), isFalse);
      expect(store.isUnreadable('claim_pack'), isTrue, reason: 'another key sealed it');
    });

    test('clear deletes sealed records with the rest', () async {
      await file('trips_data.json').writeAsBytes(cipher.seal(utf8.encode('["t"]'), 'trips_data'));
      await file('app_appearance.json').writeAsString('{}');
      final store = await RecordStore.open(dir, plainKeys: plain);
      await store.clear(keep: plain);
      expect(store.hasSealed, isFalse);
      expect(await file('trips_data.json').exists(), isFalse);
      expect(await file('app_appearance.json').exists(), isTrue);
    });
  });

  group('blobs', () {
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...List.generate(64, (i) => i)]);

    test('saves encrypted with a cipher, and loads only with it', () async {
      final store = BlobStore(dir, 'item-photos')..cipher = cipher;
      await store.save('p1', jpeg);
      final onDisk = await store.fileFor('p1')!.readAsBytes();
      expect(isSealed(onDisk), isTrue);
      expect(await store.load('p1'), jpeg);

      final locked = BlobStore(dir, 'item-photos');
      expect(await locked.load('p1'), isNull);
      expect(await locked.listIds(), ['p1']);
    });

    test('binds each file to its name, so files can’t be swapped', () async {
      final store = BlobStore(dir, 'item-photos')..cipher = cipher;
      await store.save('p1', jpeg);
      await store.fileFor('p1')!.copy(store.fileFor('p2')!.path);
      expect(await store.load('p2'), isNull);
    });

    test('convertAll encrypts plain files and decrypts them again', () async {
      final store = BlobStore(dir, 'tag-guard-video', defaultExtension: 'mp4');
      await store.save('v1', jpeg);
      await store.save('v2', jpeg, extension: 'mov');
      // Left by a conversion cut off before its rename.
      await File('${store.fileFor('v1')!.path}.tmp').writeAsBytes([1, 2, 3]);

      store.cipher = cipher;
      var files = 0;
      await store.convertAll(encrypt: true, onFile: () => files++);
      expect(files, 2);
      expect(isSealed(await store.fileFor('v1')!.readAsBytes()), isTrue);
      expect(isSealed(await store.fileFor('v2', extension: 'mov')!.readAsBytes()), isTrue);
      expect(await File('${store.fileFor('v1')!.path}.tmp').exists(), isFalse);
      expect(await store.load('v2', extension: 'mov'), jpeg);

      await store.convertAll(encrypt: false);
      expect(await store.fileFor('v1')!.readAsBytes(), jpeg);
      expect(await store.fileFor('v2', extension: 'mov')!.readAsBytes(), jpeg);
    });

    test('a store in memory keeps its bytes as they are', () async {
      final store = BlobStore.memory('item-photos')..cipher = cipher;
      expect(store.encrypts, isFalse);
      await store.save('p1', jpeg);
      expect(await store.load('p1'), jpeg);
    });

    test('takes only ids shaped like the ones it makes, so a synced id can’t name a path', () async {
      final store = BlobStore(dir, 'item-photos');
      // Next to the store's folder, where `../bagtrail-lock` would lead.
      final outside = file('bagtrail-lock.jpg');
      await outside.writeAsBytes(jpeg);

      for (final id in ['../bagtrail-lock', '..', 'a/b', r'a\b', '', 'a.b', 'x' * 129]) {
        expect(isSafeBlobId(id), isFalse, reason: id);
        await expectLater(store.save(id, jpeg), throwsArgumentError, reason: id);
        expect(() => store.fileFor(id), throwsArgumentError, reason: id);
        expect(await store.load(id), isNull, reason: id);
      }
      await store.delete(['../bagtrail-lock']);
      expect(await outside.exists(), isTrue);
      expect(await Directory('${dir.path}/item-photos').exists(), isFalse, reason: 'nothing was written');

      // The UUIDs it makes, and the short ids tests use, still work.
      for (final id in ['3f2b8c1e-9d4a-4f6b-8e2a-1c5d7e9f0a3b', 'p1', 'photo_2']) {
        expect(isSafeBlobId(id), isTrue, reason: id);
        await store.save(id, jpeg);
        expect(await store.load(id), jpeg);
      }
      await file('item-photos/not an id.jpg').writeAsBytes(jpeg);
      expect((await store.listIds())..sort(), ['3f2b8c1e-9d4a-4f6b-8e2a-1c5d7e9f0a3b', 'p1', 'photo_2']);
    });

    test('a store in memory takes the same ids', () async {
      final store = BlobStore.memory('item-photos');
      await expectLater(store.save('../x', jpeg), throwsArgumentError);
      expect(await store.load('../x'), isNull);
    });
  });

  group('app storage', () {
    Future<AppStorage> open() async {
      final records = Directory('${dir.path}/records');
      return AppStorage(
        records: await RecordStore.open(records, plainKeys: plain),
        itemPhotos: BlobStore(dir, 'item-photos'),
        claimPhotos: BlobStore(dir, 'claim-pack'),
        guardPhotos: BlobStore(dir, 'tag-guard'),
        guardVideos: BlobStore(dir, 'tag-guard-video', defaultExtension: 'mp4'),
        cacheDir: dir,
      );
    }

    test('encrypts and decrypts every record and file, telling its progress', () async {
      final storage = await open();
      storage.records.set('trips_data', '["t"]');
      await storage.itemPhotos.save('p1', Uint8List.fromList([1, 2, 3]));
      await storage.guardVideos.save('v1', Uint8List.fromList([4, 5, 6]));

      final progress = <(int, int)>[];
      await storage.encryptAll(cipher, onProgress: (done, total) => progress.add((done, total)));
      expect(progress.first, (0, 3));
      expect(progress.last, (3, 3));
      expect(isSealed(await storage.itemPhotos.fileFor('p1')!.readAsBytes()), isTrue);
      expect(isSealed(await storage.guardVideos.fileFor('v1')!.readAsBytes()), isTrue);

      final reopened = await open();
      expect(reopened.records.get('trips_data'), isNull);
      expect(await reopened.itemPhotos.load('p1'), isNull);
      await reopened.unlock(cipher);
      expect(reopened.records.get('trips_data'), '["t"]');
      expect(await reopened.itemPhotos.load('p1'), [1, 2, 3]);

      await reopened.decryptAll(cipher);
      expect(await reopened.itemPhotos.fileFor('p1')!.readAsBytes(), [1, 2, 3]);
      expect(await File('${dir.path}/records/trips_data.json').readAsString(), '["t"]');
      await reopened.itemPhotos.save('p2', Uint8List.fromList([7]));
      expect(await reopened.itemPhotos.fileFor('p2')!.readAsBytes(), [7]);
    });

    test('decryptAll says when a file is still encrypted, and keeps the key for it', () async {
      final storage = await open();
      storage.records
        ..set('trips_data', '["t"]')
        ..set('luggages_data', '["l"]');
      await storage.itemPhotos.save('p1', Uint8List.fromList([1, 2, 3]));
      await storage.encryptAll(cipher);
      // A photo and a record the key doesn't open, as a write cut off could leave them.
      final other = StorageCipher(List.filled(dataKeyBytes, 9));
      await storage.itemPhotos.fileFor('p2')!.writeAsBytes(other.seal([4, 5, 6], 'item-photos/p2.jpg'));
      await File('${dir.path}/records/luggages_data.json').writeAsBytes(other.seal(utf8.encode('["l"]'), 'luggages_data'));

      final reopened = await open();
      await reopened.unlock(cipher);
      await expectLater(reopened.decryptAll(cipher), throwsA(isA<StillEncryptedError>().having((e) => e.count, 'count', 2)));
      expect(await reopened.itemPhotos.fileFor('p1')!.readAsBytes(), [1, 2, 3]);
      expect(await File('${dir.path}/records/trips_data.json').readAsString(), '["t"]');
      expect(await reopened.records.encryptedOnDisk(), ['luggages_data']);
      expect(reopened.itemPhotos.cipher, isNotNull, reason: 'a store with a file still encrypted keeps its key');
      expect(reopened.claimPhotos.cipher, isNull);

      // With the two gone, it finishes.
      await reopened.itemPhotos.delete(['p2']);
      await File('${dir.path}/records/luggages_data.json').delete();
      await reopened.decryptAll(cipher);
      expect(await reopened.records.encryptedOnDisk(), isEmpty);
    });

    test('encryptAll says when a file is still plain, and finishes when run again', () async {
      final storage = await open();
      storage.records
        ..set('trips_data', '["t"]')
        ..set('luggages_data', '["l"]')
        ..set('app_appearance', '{"scheme":"dark"}');
      await storage.itemPhotos.save('p1', Uint8List.fromList([1, 2, 3]));
      await storage.itemPhotos.save('p2', Uint8List.fromList([4, 5, 6]));
      await storage.records.flush();
      // Folders where the temp files go, so their writes fail, as on a full disk.
      final blocked = [Directory('${dir.path}/item-photos/p2.jpg.tmp'), Directory('${dir.path}/records/luggages_data.json.tmp')];
      for (final folder in blocked) {
        await folder.create(recursive: true);
      }

      await expectLater(storage.encryptAll(cipher), throwsA(isA<StillPlainError>().having((e) => e.count, 'count', 2)));
      expect(isSealed(await storage.itemPhotos.fileFor('p1')!.readAsBytes()), isTrue);
      expect(await storage.itemPhotos.fileFor('p2')!.readAsBytes(), [4, 5, 6]);
      expect(isSealed(await File('${dir.path}/records/trips_data.json').readAsBytes()), isTrue);
      expect(await storage.records.plainOnDisk(), ['luggages_data'], reason: 'the plain keys are meant to be plain');

      for (final folder in blocked) {
        await folder.delete();
      }
      await storage.encryptAll(cipher);
      expect(isSealed(await storage.itemPhotos.fileFor('p2')!.readAsBytes()), isTrue);
      expect(await storage.records.plainOnDisk(), isEmpty);
    });

    test('deletePluginCaches deletes what plugins left in the cache and the temp folder, and nothing else', () async {
      final cache = Directory('${dir.path}/cache');
      AppStorage storageWith(List<Directory> pluginCacheDirs) => AppStorage(
        records: RecordStore.memory(),
        itemPhotos: BlobStore.memory('item-photos'),
        claimPhotos: BlobStore.memory('claim-pack'),
        guardPhotos: BlobStore.memory('tag-guard'),
        guardVideos: BlobStore.memory('tag-guard-video'),
        cacheDir: cache,
        pluginCacheDirs: pluginCacheDirs,
      );
      final plugins = [
        'cache/share_plus/trip.json',
        'cache/file_picker/receipt.pdf',
        'cache/3f2b8c1e-9d4a-4f6b-8e2a-1c5d7e9f0a3b/IMG_0001.jpg',
        'cache/image_picker8812.jpg',
        'cache/CAP1234.jpg',
        'tmp/image_picker_5A1F.jpg',
      ];
      final kept = ['cache/exports/trip.json', 'cache/notes.txt', 'cache/fonts/a.ttf', 'tmp/keep.jpg'];
      for (final name in [...plugins, ...kept]) {
        await file(name).create(recursive: true);
      }

      // In memory, the cache is the system's temp folder: nothing there is touched.
      await AppStorage.memory(cacheDir: cache).deletePluginCaches();
      expect(await file(plugins.first).exists(), isTrue);

      await storageWith([cache, Directory('${dir.path}/tmp'), Directory('${dir.path}/none')]).deletePluginCaches();
      for (final name in plugins) {
        expect(await file(name).exists(), isFalse, reason: name);
      }
      for (final name in kept) {
        expect(await file(name).exists(), isTrue, reason: name);
      }
      expect(await Directory('${dir.path}/cache/share_plus').exists(), isFalse);
    });

    test('deleteSharedFiles empties the share folders', () async {
      final storage = await open();
      for (final name in sharedFileFolders) {
        final folder = await storage.shareFolder(name);
        await File('${folder.path}/f.json').writeAsString('{}');
      }
      await storage.deleteSharedFiles();
      for (final name in sharedFileFolders) {
        expect(await Directory('${dir.path}/$name').exists(), isFalse);
      }
    });
  });
}
