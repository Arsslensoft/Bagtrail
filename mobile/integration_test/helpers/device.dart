import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';

/// The app's storage on this phone or simulator, with nothing in it. What
/// an earlier run left is erased first: the records, photos and videos, the
/// lock's file and its keys in the Keychain or Keystore.
Future<AppStorage> openEmptyStorage() async {
  final storage = await AppStorage.open();
  await eraseAll(storage);
  return storage;
}

/// Erases everything [storage] holds on this phone, as a forgotten PIN does.
Future<void> eraseAll(AppStorage storage) async {
  final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
  await lock.erase();
  lock.dispose();
}
