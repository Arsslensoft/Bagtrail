import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/app.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/app_lock/lock_gate.dart';
import 'package:bagtrail/features/settings/appearance.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/fixtures.dart';
import '../test/helpers/test_app.dart';
import 'helpers/device.dart';

const pin = '246810';
final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...List.generate(256, (i) => i % 256)]);

/// The app lock end to end on a phone or simulator: turned on from
/// settings, the files encrypted on disk, the device key in the real
/// Keychain or Keystore, and the app started again through the lock screen,
/// as `main` starts it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Pumps until [done], in real time: PINs are stretched on a background isolate.
  Future<void> waitFor(WidgetTester tester, bool Function() done, {Duration timeout = const Duration(seconds: 30)}) async {
    final end = DateTime.now().add(timeout);
    while (!done()) {
      if (DateTime.now().isAfter(end)) fail('Timed out waiting.');
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> typePin(WidgetTester tester, String digits) async {
    // On a small screen the pad's last row is below the fold.
    await tester.ensureVisible(find.bySemanticsLabel('0'));
    await tester.pump(const Duration(milliseconds: 100));
    for (final digit in digits.split('')) {
      await tester.tap(find.bySemanticsLabel(digit));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  File recordFile(AppStorage storage, String key) => File('${storage.lockFile!.parent.path}/$storageDirName/$key.json');

  /// A phone with a trip and a photo of an item on it.
  Future<AppStorage> phoneWithATrip() async {
    final storage = await openEmptyStorage();
    addTearDown(() => eraseAll(storage));
    storage.records.writeJson(StorageKeys.trips, [makeTrip(id: 't1', name: 'Summer in Lisbon').toJson()]);
    await storage.records.flush();
    await storage.itemPhotos.save('p1', photo);
    return storage;
  }

  /// Starts the app again as `main` does: the storage read from the phone's
  /// files, the lock opened, and the app behind [LockGate].
  Future<(AppStorage, AppLock)> restart(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    final storage = await AppStorage.open();
    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    await tester.pumpWidget(
      LockGate(
        lock: lock,
        appearance: Appearance.fromJson(storage.records.readJson(StorageKeys.appearance)),
        start: () {
          final container = ProviderContainer(
            overrides: [
              ...testOverrides(storage: storage),
              appLockProvider.overrideWithValue(lock),
            ],
          );
          addTearDown(container.dispose);
          return container;
        },
        app: const LuggageApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    return (storage, lock);
  }

  testWidgets('turned on from settings, it encrypts the files, and after a restart only the PIN opens the app', (tester) async {
    final storage = await phoneWithATrip();
    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    await pumpApp(tester, location: Routes.settings, storage: storage, overrides: [appLockProvider.overrideWithValue(lock)]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Lock with a PIN'), 300);
    // Away from the edge: on a small screen it stops behind the bar at the top.
    await Scrollable.ensureVisible(tester.element(find.text('Lock with a PIN')), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);

    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    await typePin(tester, pin);
    await tester.pumpAndSettle();
    await typePin(tester, pin);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on the lock'));
    await waitFor(tester, () => lock.enabled && lock.progress == null);
    await tester.pumpAndSettle();
    expect(find.text('On: everything on this phone is encrypted'), findsOneWidget);

    // On disk: the trips and the photo are ciphertext, the lock file holds no PIN, the device key is in secure storage.
    final trips = await recordFile(storage, StorageKeys.trips).readAsBytes();
    expect(isSealed(trips), isTrue);
    expect(utf8.decode(trips, allowMalformed: true), isNot(contains('Lisbon')));
    expect(isSealed(await storage.itemPhotos.fileFor('p1')!.readAsBytes()), isTrue);
    expect(await storage.lockFile!.readAsString(), isNot(contains(pin)));
    expect(await SecureDeviceSecrets().readDeviceKey(), hasLength(deviceKeyBytes));

    final (reopened, relock) = await restart(tester);
    expect(relock.locked, isTrue);
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(find.text('Summer in Lisbon'), findsNothing);

    await typePin(tester, '135790');
    await waitFor(tester, () => relock.failureCount == 1);
    expect(find.text('Wrong PIN. 4 tries left before a wait.'), findsOneWidget);

    await typePin(tester, pin);
    await waitFor(tester, () => !relock.locked);
    await tester.pumpAndSettle();
    expect(find.text('Summer in Lisbon'), findsOneWidget);
    expect(await reopened.itemPhotos.load('p1'), photo);
  });

  testWidgets('on a phone without the device key, as after a restore, the recovery code opens it and a new PIN is set', (tester) async {
    final storage = await phoneWithATrip();
    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    final secret = newRecoverySecret();
    await lock.enable(pin, PinKind.digits, recoverySecret: secret);
    // A backup carries the files, never the Keychain or Keystore item.
    await SecureDeviceSecrets().deleteAll();

    final (_, relock) = await restart(tester);
    expect(relock.canUsePin, isFalse);
    // Straight to the recovery code: no PIN can work here.
    expect(find.text('Enter your recovery code'), findsOneWidget);
    expect(find.bySemanticsLabel('2'), findsNothing);

    await tester.enterText(find.byType(EditableText), formatRecoveryCode(secret).toLowerCase());
    await tester.pump();
    await tester.tap(find.text('Open'));
    await waitFor(tester, () => relock.mustChoosePin);
    expect(find.text('Choose a new PIN'), findsOneWidget);

    await typePin(tester, '112233');
    await tester.pump(const Duration(milliseconds: 500));
    await typePin(tester, '112233');
    await waitFor(tester, () => !relock.locked);
    await tester.pumpAndSettle();
    expect(find.text('Summer in Lisbon'), findsOneWidget);
    expect(await SecureDeviceSecrets().readDeviceKey(), hasLength(deviceKeyBytes));

    final (_, third) = await restart(tester);
    expect((await third.unlock(pin)).outcome, UnlockOutcome.wrong);
    expect((await third.unlock('112233')).ok, isTrue);
  });

  testWidgets('a switch on that was cut off part way is finished at the next unlock', (tester) async {
    final storage = await phoneWithATrip();
    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());

    // As if the app was killed before this photo was encrypted.
    final unencrypted = storage.itemPhotos.fileFor('p2')!;
    await unencrypted.writeAsBytes(photo);
    final config = jsonDecode(await storage.lockFile!.readAsString()) as Map<String, Object?>;
    await storage.lockFile!.writeAsString(jsonEncode({...config, 'phase': 'encrypting'}));

    final (_, relock) = await restart(tester);
    await typePin(tester, pin);
    await waitFor(tester, () => !relock.locked);
    expect(isSealed(await unencrypted.readAsBytes()), isTrue);
    expect((jsonDecode(await storage.lockFile!.readAsString()) as Map)['phase'], 'on');
  });

  testWidgets('turning it off decrypts the files and removes the device key', (tester) async {
    final storage = await phoneWithATrip();
    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());

    final reopened = await AppStorage.open();
    final relock = await AppLock.open(storage: reopened, secrets: SecureDeviceSecrets());
    addTearDown(relock.dispose);
    expect((await relock.unlock(pin)).ok, isTrue);
    expect((await relock.disable(pin)).ok, isTrue);

    expect(await recordFile(reopened, StorageKeys.trips).readAsString(), contains('Summer in Lisbon'));
    expect(await reopened.itemPhotos.fileFor('p1')!.readAsBytes(), photo);
    expect(await reopened.lockFile!.exists(), isFalse);
    expect(await SecureDeviceSecrets().readDeviceKey(), isNull);
    expect((await AppLock.open(storage: await AppStorage.open(), secrets: SecureDeviceSecrets())).locked, isFalse);
  });

  testWidgets('the app switcher cover is wired up natively', (tester) async {
    const channel = MethodChannel('com.arsslensoft.bagtrail/privacy_cover');
    // A MissingPluginException here would mean the platform side isn't registered.
    await channel.invokeMethod<void>('setProtected', {'protected': true});
    await channel.invokeMethod<void>('setProtected', {'protected': false});
  });

  testWidgets('stretching a PIN at the lock’s real cost takes about half a second or less', (tester) async {
    final watch = Stopwatch()..start();
    await derivePinKey(pin, randomBytes(saltBytes), randomBytes(deviceKeyBytes), KdfParams.standard);
    watch.stop();
    // ignore: avoid_print
    print('Argon2id at ${KdfParams.standard.memory} KiB, ${KdfParams.standard.iterations} passes: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
