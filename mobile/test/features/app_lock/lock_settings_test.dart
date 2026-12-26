import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/app_lock/lock_config.dart';
import 'package:bagtrail/features/app_lock/lock_settings.dart';
import 'package:bagtrail/features/settings/settings_page.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../trips/helpers.dart';
import 'lock_screen_test.dart' show fast, pin, settleLock, typePin, usePhoneSize;

/// Storage in memory where two files stay plain however often they are
/// encrypted, as on a full disk.
class _FullDiskStorage extends AppStorage {
  _FullDiskStorage()
    : super(
        records: RecordStore.memory(),
        itemPhotos: BlobStore.memory('item-photos'),
        claimPhotos: BlobStore.memory('claim-pack'),
        guardPhotos: BlobStore.memory('tag-guard'),
        guardVideos: BlobStore.memory('tag-guard-video'),
        cacheDir: Directory.systemTemp,
      );

  @override
  Future<void> encryptAll(StorageCipher cipher, {void Function(int done, int total)? onProgress}) async {
    await super.encryptAll(cipher, onProgress: onProgress);
    throw StillPlainError(2);
  }
}

void main() {
  late AppStorage storage;
  late AppLock lock;

  setUp(() {
    storage = memoryStorage();
    lock = AppLock(storage: storage, secrets: MemoryDeviceSecrets(), now: () => testNow, kdf: fast);
  });

  Future<void> pumpSection(WidgetTester tester) async {
    usePhoneSize(tester);
    await pumpScreen(
      tester,
      Scaffold(
        body: ListView(padding: const EdgeInsets.all(16), children: const [AppLockSection()]),
      ),
      storage: storage,
      overrides: [appLockProvider.overrideWithValue(lock)],
    );
  }

  Future<void> turnOn(WidgetTester tester) => tester.runAsync(() => lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret()));

  testWidgets('settings has a privacy card with the lock off', (tester) async {
    useTallPhone(tester);
    // Taller still, so the privacy card, under the departure board's, is on screen.
    tester.view.physicalSize = const Size(1200, 7500);
    await pumpApp(
      tester,
      location: Routes.settings,
      storage: storage,
      overrides: [appVersionProvider.overrideWith((ref) async => '2.3.0 (41)')],
    );
    await tester.pumpAndSettle();
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Lock with a PIN'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('choosing a PIN fits a phone 320 wide', (tester) async {
    await pumpSection(tester);
    tester.view.physicalSize = const Size(320, 640) * 3;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    // The pad's last row is below the fold on a screen this short.
    await tester.ensureVisible(find.bySemanticsLabel('0'));
    await tester.pumpAndSettle();

    await typePin(tester, pin);
    await tester.pumpAndSettle();
    expect(find.text('Enter it again'), findsOneWidget);
  });

  testWidgets('turning it on: a PIN twice, the recovery code saved, then everything encrypted', (tester) async {
    await pumpSection(tester);
    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a 6-digit PIN'), findsOneWidget);

    await typePin(tester, pin);
    await tester.pump();
    await typePin(tester, pin);
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 3: your recovery code'), findsOneWidget);
    expect(find.text('I’ve saved my recovery code'), findsOneWidget);

    final turnOnButton = find.text('Turn on the lock');
    await tester.tap(turnOnButton);
    await tester.pump();
    expect(lock.enabled, isFalse, reason: 'not before the code is saved');

    await tester.ensureVisible(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’ve saved my recovery code'));
    await tester.pump();
    await tester.tap(turnOnButton);
    await settleLock(tester, () => lock.enabled && lock.progress == null);
    await tester.pumpAndSettle();
    expect(lock.enabled, isTrue);
    expect(lock.locked, isFalse);
    expect(find.text('The lock is on. Everything on this phone is encrypted.'), findsOneWidget);
    expect(find.text('On: everything on this phone is encrypted'), findsOneWidget);
  });

  testWidgets('turning it on with a file left plain says so, rather than that everything is encrypted', (tester) async {
    storage = _FullDiskStorage();
    lock = AppLock(storage: storage, secrets: MemoryDeviceSecrets(), now: () => testNow, kdf: fast);
    await pumpSection(tester);
    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    await typePin(tester, pin);
    await tester.pump();
    await typePin(tester, pin);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’ve saved my recovery code'));
    await tester.pump();
    await tester.tap(find.text('Turn on the lock'));
    await settleLock(tester, () => lock.enabled && lock.progress == null);
    await tester.pumpAndSettle();

    expect(lock.onUnfinished, isTrue);
    expect(find.textContaining('2 files couldn’t be encrypted yet'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('The lock is on. Everything on this phone is encrypted.'), findsNothing);
    expect(find.text('The lock is on, but not every file is encrypted yet.'), findsOneWidget);
    expect(find.text('On: some files aren’t encrypted yet'), findsOneWidget);
    expect(find.textContaining('Not every file could be encrypted'), findsOneWidget);
  });

  testWidgets('a passcode can be chosen instead of digits', (tester) async {
    await pumpSection(tester);
    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use a passcode instead'));
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'short');
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'paper planes 7');
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'paper planes 7');
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’ve saved my recovery code'));
    await tester.pump();
    await tester.tap(find.text('Turn on the lock'));
    await settleLock(tester, () => lock.enabled && lock.progress == null);
    expect(lock.kind, PinKind.passcode);
  });

  testWidgets('with the lock on: auto-lock, erasing after ten, and lock now', (tester) async {
    await turnOn(tester);
    await pumpSection(tester);
    expect(find.text('1 min'), findsOneWidget);

    await tester.tap(find.text('At once'));
    await settleLock(tester, () => lock.autoLock == Duration.zero);
    expect(lock.autoLock, Duration.zero);

    await tester.tap(find.text('Erase after 10 wrong PINs'));
    await settleLock(tester, () => lock.eraseAfterFailures);
    expect(lock.eraseAfterFailures, isTrue);

    await tester.tap(find.text('Lock now'));
    await tester.pump();
    expect(lock.locked, isTrue);
    expect(autoLockChoices, contains(lock.autoLock));
  });

  testWidgets('turning it off asks for the PIN, then decrypts everything', (tester) async {
    await turnOn(tester);
    await pumpSection(tester);
    await tester.tap(find.text('Lock with a PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Turn off the lock'), findsOneWidget);

    await typePin(tester, '000000');
    await settleLock(tester, () => lock.failureCount == 1);
    expect(find.text('Wrong PIN. 4 tries left before a wait.'), findsOneWidget);
    expect(lock.enabled, isTrue);

    await typePin(tester, pin);
    await settleLock(tester, () => !lock.enabled);
    await tester.pumpAndSettle();
    expect(lock.enabled, isFalse);
    expect(find.text('The lock is off. Nothing on this phone is encrypted now.'), findsOneWidget);
  });

  testWidgets('changing the PIN asks for the current one, then a new one twice', (tester) async {
    await turnOn(tester);
    await pumpSection(tester);
    await tester.tap(find.text('Change PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your current PIN.'), findsOneWidget);

    await typePin(tester, pin);
    await settleLock(tester, () => find.text('Choose a 6-digit PIN').evaluate().isNotEmpty);
    await typePin(tester, '135791');
    await tester.pump();
    await typePin(tester, '135791');
    await settleLock(tester, () => find.text('The new PIN is set.').evaluate().isNotEmpty);
    expect(find.text('The new PIN is set.'), findsOneWidget);

    lock.lockNow();
    final old = await tester.runAsync(() => lock.unlock(pin));
    expect(old!.outcome, UnlockOutcome.wrong);
    final changed = await tester.runAsync(() => lock.unlock('135791'));
    expect(changed!.ok, isTrue);
  });

  testWidgets('a new recovery code is shown once the PIN is right, and replaces the old one', (tester) async {
    late String oldCode;
    await tester.runAsync(() async {
      final secret = newRecoverySecret();
      oldCode = formatRecoveryCode(secret);
      await lock.enable(pin, PinKind.digits, recoverySecret: secret);
    });
    await pumpSection(tester);
    await tester.tap(find.text('New recovery code'));
    await tester.pumpAndSettle();
    await typePin(tester, pin);
    await settleLock(tester, () => find.text('I’ve saved my recovery code').evaluate().isNotEmpty);

    await tester.ensureVisible(find.text('I’ve saved my recovery code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’ve saved my recovery code'));
    await tester.pump();
    await tester.tap(find.text('Use the new code'));
    await settleLock(tester, () => find.textContaining('The old one no longer works').evaluate().isNotEmpty);
    expect(find.text('The new recovery code is set. The old one no longer works.'), findsOneWidget);

    lock.lockNow();
    expect(await tester.runAsync(() => lock.unlockWithRecovery(oldCode)), isFalse);
  });
}
