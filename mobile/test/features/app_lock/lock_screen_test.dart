import 'dart:async';
import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/app_lock/lock_gate.dart';
import 'package:bagtrail/features/app_lock/lock_screen.dart';
import 'package:bagtrail/features/settings/appearance.dart';
import 'package:bagtrail/features/trips/trips_page.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/widgets/undo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

const fast = KdfParams(memory: 64, iterations: 1);
const pin = '246810';

/// Waits, in real time, until [done] or about two seconds pass: PINs are
/// checked on a background isolate, which fake time doesn't drive.
Future<void> settleLock(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

/// A phone's screen, which fits the number pad.
void usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(393, 852) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> typePin(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(digit));
    await tester.pump();
  }
}

void main() {
  late AppStorage storage;
  late MemoryDeviceSecrets secrets;
  late DateTime now;
  late Duration uptime;
  late AppLock lock;
  late String recoveryCode;

  setUp(() {
    storage = memoryStorage({StorageKeys.trips: '[{"id":"t1","name":"Lisbon","createdAt":"2026-10-01T00:00:00.000Z"}]'});
    secrets = MemoryDeviceSecrets();
    now = testNow;
    uptime = Duration.zero;
    lock = AppLock(storage: storage, secrets: secrets, now: () => now, uptime: () => uptime, kdf: fast);
  });

  /// Turns the lock on and puts the lock screen up.
  Future<void> lockIt(WidgetTester tester, {bool erase = false}) async {
    usePhoneSize(tester);
    await tester.runAsync(() async {
      final secret = newRecoverySecret();
      recoveryCode = formatRecoveryCode(secret);
      await lock.enable(pin, PinKind.digits, recoverySecret: secret);
      if (erase) await lock.setEraseAfterFailures(true);
    });
    lock.lockNow();
  }

  Future<void> pumpLockScreen(WidgetTester tester) async {
    await pumpScreen(tester, LockScreen(lock: lock), storage: storage);
  }

  testWidgets('opens with the right PIN, and says how many tries are left after a wrong one', (tester) async {
    await lockIt(tester);
    await pumpLockScreen(tester);
    expect(find.text('Enter your PIN'), findsOneWidget);

    await typePin(tester, '135790');
    await settleLock(tester, () => lock.failureCount > 0);
    expect(find.text('Wrong PIN. 4 tries left before a wait.'), findsOneWidget);
    expect(lock.locked, isTrue);

    await typePin(tester, pin);
    await settleLock(tester, () => !lock.locked);
    expect(lock.locked, isFalse);
  });

  testWidgets('fits a phone 320 wide, and opens there', (tester) async {
    await lockIt(tester);
    tester.view.physicalSize = const Size(320, 640) * 3;
    await pumpLockScreen(tester);

    await typePin(tester, pin);
    await settleLock(tester, () => !lock.locked);
    expect(lock.locked, isFalse);
  });

  testWidgets('counts the wait down and takes no PIN until it is over', (tester) async {
    await lockIt(tester);
    await pumpLockScreen(tester);
    for (var i = 1; i <= freeAttempts; i++) {
      await typePin(tester, '000000');
      await settleLock(tester, () => lock.failureCount == i);
    }
    expect(find.text('Too many wrong PINs. Try again in 0:30.'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('2'));
    await tester.pump();
    expect(find.bySemanticsLabel('PIN'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('PIN')).value, '0 of 6 digits entered');

    uptime += const Duration(seconds: 10);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Too many wrong PINs. Try again in 0:20.'), findsOneWidget);

    uptime += const Duration(seconds: 20);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Try again in'), findsNothing);
  });

  testWidgets('warns before ten wrong PINs erase everything, when that is on', (tester) async {
    await lockIt(tester, erase: true);
    await pumpLockScreen(tester);
    for (var i = 1; i <= 9; i++) {
      await typePin(tester, '000000');
      await settleLock(tester, () => lock.failureCount == i);
      // Past each wait.
      uptime += const Duration(hours: 2);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('One more wrong PIN erases everything on this phone.'), findsOneWidget);
  });

  testWidgets('the recovery code opens it, then a new PIN is chosen twice', (tester) async {
    await lockIt(tester);
    await pumpLockScreen(tester);
    await tester.tap(find.text('Use recovery code'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), formatRecoveryCode(Uint8List(recoverySecretBytes)));
    await tester.pump();
    await tester.tap(find.text('Open'));
    await settleLock(tester, () => false);
    expect(find.textContaining('That code doesn’t open this app'), findsOneWidget);

    await tester.enterText(find.byType(TextField), recoveryCode.toLowerCase());
    await tester.pump();
    await tester.tap(find.text('Open'));
    await settleLock(tester, () => lock.mustChoosePin);
    expect(find.text('Choose a new PIN'), findsOneWidget);
    expect(lock.locked, isTrue);

    await typePin(tester, '112233');
    await tester.pump();
    expect(find.text('Enter it again'), findsOneWidget);
    await typePin(tester, '112299');
    await tester.pump();
    expect(find.text('The two didn’t match. Choose your PIN again.'), findsOneWidget);

    await typePin(tester, '112233');
    await tester.pump();
    await typePin(tester, '112233');
    await settleLock(tester, () => !lock.locked);
    expect(lock.locked, isFalse);
    expect(lock.mustChoosePin, isFalse);
  });

  testWidgets('without the device key, it asks for the recovery code', (tester) async {
    await lockIt(tester);
    secrets.deviceKey = null;
    await pumpLockScreen(tester);
    await typePin(tester, pin);
    await settleLock(tester, () => !lock.canUsePin);
    expect(find.text('Enter your recovery code'), findsOneWidget);
    expect(find.textContaining('doesn’t have the key that goes with your PIN'), findsOneWidget);
    expect(find.text('Use the PIN'), findsNothing);
  });

  testWidgets('a damaged lock offers only to erase everything', (tester) async {
    usePhoneSize(tester);
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('lock-screen'));
    addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
    final file = File('${dir!.path}/bagtrail-lock.json');
    await tester.runAsync(() => file.writeAsString('{"version": 99}'));
    final onDisk = AppStorage(
      records: storage.records,
      itemPhotos: storage.itemPhotos,
      claimPhotos: storage.claimPhotos,
      guardPhotos: storage.guardPhotos,
      guardVideos: storage.guardVideos,
      cacheDir: dir,
      lockFile: file,
    );
    await tester.runAsync(() async => lock = await AppLock.open(storage: onDisk, secrets: secrets, kdf: fast));
    expect(lock.damaged, isTrue);

    await pumpLockScreen(tester);
    expect(find.text('The lock can’t be opened'), findsOneWidget);
    await tester.tap(find.text('Erase everything'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erase'));
    await settleLock(tester, () => !lock.locked);
    expect(lock.damaged, isFalse);
    expect(storage.records.get(StorageKeys.trips), isNull);
  });

  testWidgets('the gate starts the app only once the lock opens', (tester) async {
    useReducedMotion(tester);
    await lockIt(tester);
    var started = 0;
    ProviderContainer start() {
      started++;
      final container = ProviderContainer(
        overrides: [
          ...testOverrides(storage: storage),
          appLockProvider.overrideWithValue(lock),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    await tester.pumpWidget(
      LockGate(
        lock: lock,
        appearance: const Appearance(),
        start: start,
        app: const Text('the app', textDirection: TextDirection.ltr),
      ),
    );
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(started, 0);

    await typePin(tester, pin);
    await settleLock(tester, () => !lock.locked);
    await tester.pump();
    expect(started, 1);
    expect(find.text('the app'), findsOneWidget);
  });

  group('the cover over the running app', () {
    Future<void> pumpUnlockedApp(WidgetTester tester) async {
      usePhoneSize(tester);
      await tester.runAsync(() async {
        await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());
      });
      await pumpApp(tester, storage: storage, overrides: [appLockProvider.overrideWithValue(lock)]);
      await tester.pumpAndSettle();
      expect(find.byType(TripsPage), findsOneWidget);
    }

    testWidgets('hides the app behind the lock screen, keeping it underneath', (tester) async {
      await pumpUnlockedApp(tester);
      lock.lockNow();
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsOneWidget);
      expect(find.byType(TripsPage), findsNothing);
      expect(find.byType(TripsPage, skipOffstage: false), findsOneWidget);

      await typePin(tester, pin);
      await settleLock(tester, () => !lock.locked);
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsNothing);
      expect(find.byType(TripsPage), findsOneWidget);
    });

    testWidgets('locks when the app goes to the background, with auto-lock set to at once', (tester) async {
      await pumpUnlockedApp(tester);
      await tester.runAsync(() => lock.setAutoLock(Duration.zero));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(lock.locked, isTrue);
      // Frames resume with the app.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsOneWidget);
    });

    testWidgets('takes the app’s snackbars down as it locks, and shows none over the lock screen', (tester) async {
      await pumpUnlockedApp(tester);
      final app = tester.element(find.byType(TripsPage));
      var undone = false;
      showUndoSnack(app, 'Bag removed', onUndo: () => undone = true);
      await tester.pump();
      expect(find.text('Undo'), findsOneWidget);

      lock.lockNow();
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsOneWidget);
      expect(find.text('Undo', skipOffstage: false), findsNothing);

      // One the app shows while locked, as an export that fails late would.
      showUndoSnack(app, 'Item removed', onUndo: () => undone = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Item removed'), findsNothing, reason: 'not on the lock screen');
      expect(find.text('Undo'), findsNothing);
      expect(undone, isFalse);
    });

    testWidgets('the back button doesn’t go back in the app underneath', (tester) async {
      usePhoneSize(tester);
      await tester.runAsync(() => lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret()));
      final (_, router) = await pumpApp(tester, storage: storage, overrides: [appLockProvider.overrideWithValue(lock)]);
      await tester.pumpAndSettle();
      unawaited(router.push(Routes.trip('t1')));
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), Routes.trip('t1'));
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      lock.lockNow();
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(calls, contains('SystemNavigator.pop'), reason: 'it leaves the app, as back on its first screen does');
      expect(router.state.uri.toString(), Routes.trip('t1'));

      await typePin(tester, pin);
      await settleLock(tester, () => !lock.locked);
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), Routes.trip('t1'));
      // Unlocked, back goes back in the app again.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), Routes.home);
    });

    testWidgets('locks on return after a minute away, by default', (tester) async {
      await pumpUnlockedApp(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(lock.locked, isFalse);
      now = now.add(const Duration(minutes: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsOneWidget);
    });
  });
}
