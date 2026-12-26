import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:flutter_test/flutter_test.dart';

const fast = KdfParams(memory: 64, iterations: 1);
const pin = '246810';

void main() {
  late Directory dir;
  late MemoryDeviceSecrets secrets;
  late DateTime now;
  late Duration uptime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('app-lock');
    secrets = MemoryDeviceSecrets();
    now = DateTime.utc(2026, 10, 25, 9);
    uptime = Duration.zero;
  });

  /// Lets [time] pass, by both clocks.
  void later(Duration time) {
    now = now.add(time);
    uptime += time;
  }

  tearDown(() async => dir.delete(recursive: true));

  /// The app's storage in [dir], laid out as on a phone, opened as at start.
  Future<AppStorage> openStorage() async => AppStorage(
    records: await RecordStore.open(Directory('${dir.path}/bagtrail-data'), plainKeys: StorageKeys.plainWhenLocked),
    itemPhotos: BlobStore(dir, 'item-photos'),
    claimPhotos: BlobStore(dir, 'claim-pack'),
    guardPhotos: BlobStore(dir, 'tag-guard'),
    guardVideos: BlobStore(dir, 'tag-guard-video', defaultExtension: 'mp4'),
    cacheDir: Directory('${dir.path}/cache'),
    pluginCacheDirs: [Directory('${dir.path}/cache')],
    lockFile: File('${dir.path}/bagtrail-lock.json'),
  );

  Future<AppLock> openLock(AppStorage storage) =>
      AppLock.open(storage: storage, secrets: secrets, now: () => now, uptime: () => uptime, kdf: fast);

  File record(String key) => File('${dir.path}/bagtrail-data/$key.json');
  final photo = Uint8List.fromList([0xff, 0xd8, 1, 2, 3]);

  /// A phone with a trip, a photo and a shared file, and the lock turned on. Returns the recovery code.
  Future<String> turnOn({PinKind kind = PinKind.digits, String secret = pin}) async {
    final storage = await openStorage();
    storage.records.set(StorageKeys.trips, '[{"id":"t1","name":"Lisbon"}]');
    storage.records.set(StorageKeys.appearance, '{"scheme":"light"}');
    await storage.itemPhotos.save('p1', photo);
    final exports = await storage.shareFolder('exports');
    await File('${exports.path}/trip.json').writeAsString('{"name":"Lisbon"}');
    await storage.records.flush();

    final lock = await openLock(storage);
    final recovery = newRecoverySecret();
    await lock.enable(secret, kind, recoverySecret: recovery);
    return formatRecoveryCode(recovery);
  }

  test('is off until turned on', () async {
    final lock = await openLock(await openStorage());
    expect(lock.enabled, isFalse);
    expect(lock.locked, isFalse);
    expect(await File('${dir.path}/bagtrail-lock.json').exists(), isFalse);
  });

  test('turning it on encrypts every record but the plain ones, and every photo', () async {
    await turnOn();
    final trips = await record(StorageKeys.trips).readAsBytes();
    expect(isSealed(trips), isTrue);
    expect(utf8.decode(trips, allowMalformed: true), isNot(contains('Lisbon')));
    expect(await record(StorageKeys.appearance).readAsString(), '{"scheme":"light"}');
    expect(isSealed(await File('${dir.path}/item-photos/p1.jpg').readAsBytes()), isTrue);
    expect(await Directory('${dir.path}/cache/exports').exists(), isFalse);

    final config = jsonDecode(await File('${dir.path}/bagtrail-lock.json').readAsString()) as Map;
    expect(config['phase'], 'on');
    expect(jsonEncode(config), isNot(contains(pin)));
    expect(secrets.deviceKey, hasLength(deviceKeyBytes));
  });

  test('at the next start it is locked, and opens with the PIN only', () async {
    await turnOn();
    final storage = await openStorage();
    final lock = await openLock(storage);
    expect(lock.enabled, isTrue);
    expect(lock.locked, isTrue);
    expect(storage.records.get(StorageKeys.trips), isNull);
    expect(storage.records.get(StorageKeys.appearance), '{"scheme":"light"}');
    expect(await storage.itemPhotos.load('p1'), isNull);

    final wrong = await lock.unlock('135790');
    expect(wrong.outcome, UnlockOutcome.wrong);
    expect(wrong.attemptsLeft, 4);
    expect(lock.locked, isTrue);

    final right = await lock.unlock(pin);
    expect(right.ok, isTrue);
    expect(lock.locked, isFalse);
    expect(lock.failureCount, 0);
    expect(storage.records.get(StorageKeys.trips), contains('Lisbon'));
    expect(await storage.itemPhotos.load('p1'), photo);
  });

  test('takes a passcode of letters and digits as well', () async {
    await turnOn(kind: PinKind.passcode, secret: 'paper planes 7');
    final lock = await openLock(await openStorage());
    expect(lock.kind, PinKind.passcode);
    expect((await lock.unlock('paper planes 7')).ok, isTrue);
  });

  test('waits longer after each wrong PIN past five, and the count survives a restart', () async {
    await turnOn();
    var lock = await openLock(await openStorage());
    for (var i = 0; i < 4; i++) {
      expect((await lock.unlock('000000')).outcome, UnlockOutcome.wrong);
    }
    final fifth = await lock.unlock('000000');
    expect(fifth.wait, const Duration(seconds: 30));
    expect(fifth.attemptsLeft, 1);

    // Even the right PIN waits.
    final early = await lock.unlock(pin);
    expect(early.outcome, UnlockOutcome.waiting);
    expect(lock.locked, isTrue);

    lock = await openLock(await openStorage());
    expect(lock.failureCount, 5);
    expect(lock.waitLeft, const Duration(seconds: 30));

    later(const Duration(seconds: 31));
    expect((await lock.unlock('000000')).wait, const Duration(minutes: 1));
    later(const Duration(minutes: 1));
    expect((await lock.unlock(pin)).ok, isTrue);
    expect(secrets.failures.count, 0);
  });

  test('a clock set back doesn’t make the wait longer', () async {
    await turnOn();
    final lock = await openLock(await openStorage());
    for (var i = 0; i < 5; i++) {
      await lock.unlock('000000');
    }
    now = now.subtract(const Duration(days: 1));
    expect(lock.waitLeft, const Duration(seconds: 30));
    uptime += const Duration(seconds: 31);
    expect(lock.waitLeft, Duration.zero);
  });

  test('a clock set forward doesn’t end the wait', () async {
    await turnOn();
    final lock = await openLock(await openStorage());
    for (var i = 0; i < 5; i++) {
      await lock.unlock('000000');
    }
    now = now.add(const Duration(hours: 2));
    expect(lock.waitLeft, const Duration(seconds: 30));
    expect((await lock.unlock(pin)).outcome, UnlockOutcome.waiting);
  });

  test('a clock set back before the last wrong PIN means the whole wait at the next start', () async {
    await turnOn();
    var lock = await openLock(await openStorage());
    for (var i = 0; i < 5; i++) {
      await lock.unlock('000000');
    }
    later(const Duration(seconds: 20));
    now = now.subtract(const Duration(days: 1));
    uptime = Duration.zero; // a new start

    lock = await openLock(await openStorage());
    expect(lock.waitLeft, const Duration(seconds: 30));
    uptime += const Duration(seconds: 31);
    expect((await lock.unlock(pin)).ok, isTrue);
  });

  test('erases the data after ten wrong PINs, when asked to', () async {
    await turnOn();
    var lock = await openLock(await openStorage());
    await lock.unlock(pin);
    await lock.setEraseAfterFailures(true);

    final storage = await openStorage();
    lock = await openLock(storage);
    UnlockResult? last;
    for (var i = 0; i < eraseAfterAttempts; i++) {
      last = await lock.unlock('000000');
      later(const Duration(hours: 2));
    }
    expect(last!.outcome, UnlockOutcome.erased);
    expect(lock.enabled, isFalse);
    expect(lock.locked, isFalse);
    expect(await record(StorageKeys.trips).exists(), isFalse);
    expect(await File('${dir.path}/item-photos/p1.jpg').exists(), isFalse);
    expect(await record(StorageKeys.appearance).exists(), isTrue);
    expect(await File('${dir.path}/bagtrail-lock.json').exists(), isFalse);
    expect(secrets.deviceKey, isNull);

    // What is saved afterwards is plain again.
    storage.records.set(StorageKeys.trips, '[]');
    await storage.records.flush();
    expect(await record(StorageKeys.trips).readAsString(), '[]');
  });

  test('on a phone without the device key, only the recovery code opens it, then a new PIN is chosen', () async {
    final code = await turnOn();
    secrets = MemoryDeviceSecrets(); // a backup restored to another phone
    final storage = await openStorage();
    var lock = await openLock(storage);
    expect(lock.canUsePin, isFalse);
    expect((await lock.unlock(pin)).outcome, UnlockOutcome.noDeviceKey);

    expect(await lock.unlockWithRecovery(formatRecoveryCode(Uint8List(recoverySecretBytes))), isFalse);
    expect(await lock.unlockWithRecovery(code.toLowerCase()), isTrue);
    expect(lock.mustChoosePin, isTrue);
    expect(lock.locked, isTrue, reason: 'shut until a new PIN is chosen');
    expect(storage.records.get(StorageKeys.trips), contains('Lisbon'));

    await lock.setPin('112233', PinKind.digits);
    expect(lock.mustChoosePin, isFalse);
    expect(lock.locked, isFalse);
    lock = await openLock(await openStorage());
    expect(lock.canUsePin, isTrue);
    expect((await lock.unlock(pin)).outcome, UnlockOutcome.wrong);
    expect((await lock.unlock('112233')).ok, isTrue);
  });

  test('changing the PIN and the recovery code retires the old ones', () async {
    final oldCode = await turnOn();
    var lock = await openLock(await openStorage());
    await lock.unlock(pin);
    expect((await lock.checkPin(pin)).ok, isTrue);
    await lock.setPin('987654', PinKind.digits);
    final secret = newRecoverySecret();
    await lock.replaceRecovery(secret);

    lock = await openLock(await openStorage());
    expect((await lock.unlock(pin)).outcome, UnlockOutcome.wrong);
    expect(await lock.unlockWithRecovery(oldCode), isFalse);
    expect(await lock.unlockWithRecovery(formatRecoveryCode(secret)), isTrue);
  });

  test('turning it off decrypts everything and removes the lock and its secrets', () async {
    await turnOn();
    final storage = await openStorage();
    final lock = await openLock(storage);
    await lock.unlock(pin);
    expect((await lock.disable('000000')).outcome, UnlockOutcome.wrong);
    expect(lock.enabled, isTrue);

    expect((await lock.disable(pin)).ok, isTrue);
    expect(lock.enabled, isFalse);
    expect(await record(StorageKeys.trips).readAsString(), contains('Lisbon'));
    expect(await File('${dir.path}/item-photos/p1.jpg').readAsBytes(), photo);
    expect(await File('${dir.path}/bagtrail-lock.json').exists(), isFalse);
    expect(lock.onUnfinished, isFalse);
    expect(secrets.deviceKey, isNull);

    final reopened = await openLock(await openStorage());
    expect(reopened.locked, isFalse);
  });

  test('turning it off keeps the lock and its keys while a file is still encrypted, and finishes when tried again', () async {
    await turnOn();
    final storage = await openStorage();
    final lock = await openLock(storage);
    await lock.unlock(pin);
    // A photo the key doesn't open, as a write cut off could leave it.
    final broken = File('${dir.path}/item-photos/p2.jpg');
    await broken.writeAsBytes(StorageCipher(List.filled(dataKeyBytes, 9)).seal(photo, 'item-photos/p2.jpg'));

    await expectLater(lock.disable(pin), throwsA(isA<StillEncryptedError>()));
    expect(lock.enabled, isTrue);
    expect(lock.offUnfinished, isTrue);
    expect(lock.locked, isFalse);
    expect(secrets.deviceKey, isNotNull);
    final lockFile = File('${dir.path}/bagtrail-lock.json');
    expect((jsonDecode(await lockFile.readAsString()) as Map)['phase'], 'decrypting');
    expect(await File('${dir.path}/item-photos/p1.jpg').readAsBytes(), photo);
    expect(await record(StorageKeys.trips).readAsString(), contains('Lisbon'));

    await broken.delete();
    expect((await lock.disable(pin)).ok, isTrue);
    expect(lock.enabled, isFalse);
    expect(lock.offUnfinished, isFalse);
    expect(secrets.deviceKey, isNull);
    expect(await lockFile.exists(), isFalse);
  });

  test('a switch off that still can’t finish at the next start opens the app, with the lock on', () async {
    await turnOn();
    final lockFile = File('${dir.path}/bagtrail-lock.json');
    final config = jsonDecode(await lockFile.readAsString()) as Map<String, Object?>;
    await lockFile.writeAsString(jsonEncode({...config, 'phase': 'decrypting'}));
    await File('${dir.path}/tag-guard/g1.jpg').create(recursive: true);
    await File('${dir.path}/tag-guard/g1.jpg').writeAsBytes(StorageCipher(List.filled(dataKeyBytes, 9)).seal(photo, 'tag-guard/g1.jpg'));

    final storage = await openStorage();
    final lock = await openLock(storage);
    expect((await lock.unlock(pin)).ok, isTrue);
    expect(lock.locked, isFalse);
    expect(lock.enabled, isTrue);
    expect(lock.offUnfinished, isTrue);
    expect(secrets.deviceKey, isNotNull);
    expect(storage.records.get(StorageKeys.trips), contains('Lisbon'));
    expect(await storage.itemPhotos.load('p1'), photo);
  });

  test('turning it on with a file that can’t be encrypted doesn’t say it is done, and finishes at a later unlock', () async {
    final storage = await openStorage();
    storage.records.set(StorageKeys.trips, '[{"id":"t1","name":"Lisbon"}]');
    await storage.itemPhotos.save('p1', photo);
    await storage.records.flush();
    // A folder where the photo's temp file goes, so its write fails, as on a full disk.
    final blocked = Directory('${dir.path}/item-photos/p1.jpg.tmp');
    await blocked.create(recursive: true);
    final lockFile = File('${dir.path}/bagtrail-lock.json');

    final lock = await openLock(storage);
    await expectLater(
      lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret()),
      throwsA(isA<StillPlainError>().having((e) => e.count, 'count', 1)),
    );
    expect(lock.enabled, isTrue);
    expect(lock.onUnfinished, isTrue);
    expect(lock.locked, isFalse);
    expect((jsonDecode(await lockFile.readAsString()) as Map)['phase'], 'encrypting');
    expect(await File('${dir.path}/item-photos/p1.jpg').readAsBytes(), photo);
    expect(isSealed(await record(StorageKeys.trips).readAsBytes()), isTrue);

    // Still blocked at the next start: the app opens all the same, with the switch still to finish.
    var reopened = await openLock(await openStorage());
    expect((await reopened.unlock(pin)).ok, isTrue);
    expect(reopened.locked, isFalse);
    expect(reopened.onUnfinished, isTrue);
    expect((jsonDecode(await lockFile.readAsString()) as Map)['phase'], 'encrypting');

    await blocked.delete();
    reopened = await openLock(await openStorage());
    expect((await reopened.unlock(pin)).ok, isTrue);
    expect(reopened.onUnfinished, isFalse);
    expect((jsonDecode(await lockFile.readAsString()) as Map)['phase'], 'on');
    expect(isSealed(await File('${dir.path}/item-photos/p1.jpg').readAsBytes()), isTrue);
  });

  test('turning it on deletes the copies plugins left in the cache', () async {
    final storage = await openStorage();
    final left = [File('${dir.path}/cache/share_plus/trip.json'), File('${dir.path}/cache/image_picker123.jpg')];
    for (final file in left) {
      await file.create(recursive: true);
    }
    final lock = await openLock(storage);
    await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());
    for (final file in left) {
      expect(await file.exists(), isFalse, reason: file.path);
    }
  });

  test('a switch on that was cut off part way is finished at the next unlock', () async {
    await turnOn();
    // As if the app was killed before this photo was encrypted.
    await File('${dir.path}/tag-guard/g1.jpg').create(recursive: true);
    await File('${dir.path}/tag-guard/g1.jpg').writeAsBytes(photo);
    final lockFile = File('${dir.path}/bagtrail-lock.json');
    final config = jsonDecode(await lockFile.readAsString()) as Map<String, Object?>;
    await lockFile.writeAsString(jsonEncode({...config, 'phase': 'encrypting'}));

    final storage = await openStorage();
    final lock = await openLock(storage);
    expect((await lock.unlock(pin)).ok, isTrue);
    expect(isSealed(await File('${dir.path}/tag-guard/g1.jpg').readAsBytes()), isTrue);
    expect((jsonDecode(await lockFile.readAsString()) as Map)['phase'], 'on');
  });

  test('a switch off that was cut off part way is finished at the next unlock', () async {
    await turnOn();
    final lockFile = File('${dir.path}/bagtrail-lock.json');
    final config = jsonDecode(await lockFile.readAsString()) as Map<String, Object?>;
    await lockFile.writeAsString(jsonEncode({...config, 'phase': 'decrypting'}));

    final lock = await openLock(await openStorage());
    expect(lock.locked, isTrue);
    expect((await lock.unlock(pin)).ok, isTrue);
    expect(lock.enabled, isFalse);
    expect(await record(StorageKeys.trips).readAsString(), contains('Lisbon'));
    expect(await lockFile.exists(), isFalse);
  });

  test('deletes the files made for sharing at start, and on coming back to a locked app', () async {
    await turnOn();
    final storage = await openStorage();
    final exports = await storage.shareFolder('exports');
    await File('${exports.path}/trip.json').writeAsString('{"name":"Lisbon"}');
    final lock = await openLock(storage);
    expect(await exports.exists(), isFalse);

    await lock.unlock(pin);
    await storage.shareFolder('exports');
    await File('${exports.path}/trip.json').writeAsString('{"name":"Lisbon"}');
    lock.wentToBackground();
    // Still there while away: another app may be reading it.
    expect(await exports.exists(), isTrue);
    now = now.add(const Duration(minutes: 2));
    lock.returnedToForeground();
    expect(lock.locked, isTrue);
    // Deleted in the background, as the app comes back.
    for (var i = 0; i < 50 && await exports.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await exports.exists(), isFalse);
  });

  test('removes a device key an earlier install left behind', () async {
    secrets.deviceKey = Uint8List(deviceKeyBytes);
    final lock = await openLock(await openStorage());
    expect(lock.enabled, isFalse);
    expect(secrets.deviceKey, isNull);
  });

  test('a damaged lock file keeps the app shut until everything is erased', () async {
    await turnOn();
    await File('${dir.path}/bagtrail-lock.json').writeAsString('{not json');
    final lock = await openLock(await openStorage());
    expect(lock.damaged, isTrue);
    expect(lock.locked, isTrue);
    await lock.erase();
    expect(lock.damaged, isFalse);
    expect(lock.locked, isFalse);
    expect(await record(StorageKeys.trips).exists(), isFalse);
  });

  test('encrypted records without a lock file count as damaged', () async {
    await turnOn();
    await File('${dir.path}/bagtrail-lock.json').delete();
    final lock = await openLock(await openStorage());
    expect(lock.damaged, isTrue);
  });

  group('auto-lock', () {
    Future<AppLock> unlocked() async {
      await turnOn();
      final lock = await openLock(await openStorage());
      await lock.unlock(pin);
      return lock;
    }

    test('locks after a minute away, by default', () async {
      final lock = await unlocked();
      expect(lock.autoLock, const Duration(minutes: 1));
      lock.wentToBackground();
      now = now.add(const Duration(seconds: 30));
      lock.returnedToForeground();
      expect(lock.locked, isFalse);

      lock.wentToBackground();
      now = now.add(const Duration(minutes: 1));
      lock.returnedToForeground();
      expect(lock.locked, isTrue);
      expect((await lock.unlock(pin)).ok, isTrue);
    });

    test('locks on return when the clock went back while away', () async {
      final lock = await unlocked();
      lock.wentToBackground();
      now = now.subtract(const Duration(hours: 1));
      lock.returnedToForeground();
      expect(lock.locked, isTrue);
    });

    test('locks after a minute away by the steady clock, though the wall clock was set back as far', () async {
      final lock = await unlocked();
      lock.wentToBackground();
      uptime += const Duration(minutes: 2);
      lock.returnedToForeground();
      expect(lock.locked, isTrue);
    });

    test('locks at once when set to', () async {
      final lock = await unlocked();
      await lock.setAutoLock(Duration.zero);
      lock.wentToBackground();
      expect(lock.locked, isTrue);
    });

    test('lock now puts the lock screen up, and does nothing with the lock off', () async {
      final off = await openLock(await openStorage());
      off.lockNow();
      expect(off.locked, isFalse);

      final lock = await unlocked();
      lock.lockNow();
      expect(lock.locked, isTrue);
    });
  });
}
