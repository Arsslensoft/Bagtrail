import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/fixtures.dart';
import 'helpers/device.dart';

/// The app lock on a phone or simulator: the device key in the real
/// Keychain or Keystore, and the records encrypted in the phone's files.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('encrypts the records on the phone and opens them with the PIN after a restart', (tester) async {
    final storage = await openEmptyStorage();
    addTearDown(() => eraseAll(storage));
    storage.records.writeJson(StorageKeys.trips, [makeTrip(name: 'Summer in Lisbon').toJson()]);

    final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
    addTearDown(lock.dispose);
    await lock.enable('246810', PinKind.digits, recoverySecret: newRecoverySecret());
    await storage.records.flush();

    final file = File('${storage.lockFile!.parent.path}/$storageDirName/${StorageKeys.trips}.json');
    expect(isSealed(await file.readAsBytes()), isTrue);

    // The app starts again: the records stay sealed until the PIN, which
    // works only with the device key read back from secure storage.
    final reopened = await AppStorage.open();
    final relock = await AppLock.open(storage: reopened, secrets: SecureDeviceSecrets());
    addTearDown(relock.dispose);
    expect(relock.locked, isTrue);
    expect(relock.canUsePin, isTrue);
    expect(reopened.records.hasSealed, isTrue);

    expect((await relock.unlock('135790')).outcome, UnlockOutcome.wrong);
    expect((await relock.unlock('246810')).ok, isTrue);
    final trips = reopened.records.readJson(StorageKeys.trips)! as List<Object?>;
    expect(Trip.fromJson(trips.single! as Map<String, Object?>).name, 'Summer in Lisbon');
  });
}
