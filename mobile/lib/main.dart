import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app.dart';
import 'core/providers.dart';
import 'core/storage/app_storage.dart';
import 'core/storage/keys.dart';
import 'core/time_zones.dart';
import 'data/trips_repository.dart';
import 'features/app_lock/app_lock.dart';
import 'features/app_lock/device_secrets.dart';
import 'features/app_lock/lock_gate.dart';
import 'features/app_lock/privacy_cover.dart';
import 'features/claim_pack/store.dart';
import 'features/settings/appearance.dart';
import 'utils/item_photos.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  // Dates and times follow the phone's language, as toLocaleDateString did.
  await initializeDateFormatting();
  Intl.defaultLocale = Intl.verifiedLocale(Platform.localeName, DateFormat.localeExists, onFailure: (_) => 'en_US');

  // Every record is read before the first frame, so it is already right.
  // With the app lock on, the encrypted ones wait for the PIN. The phone's
  // time zone too, which trips without one of their own read in.
  final (storage, package, zone) = await (AppStorage.open(), PackageInfo.fromPlatform(), readPhoneZone()).wait;
  final lock = await AppLock.open(storage: storage, secrets: SecureDeviceSecrets());
  keepPrivacyCover(lock);

  // Only once the records can be read: run on sealed ones, the sweeps would
  // see no bags and delete every photo.
  ProviderContainer start() {
    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(storage),
        appReleaseProvider.overrideWithValue(package.version),
        phoneZoneProvider.overrideWith(() => PhoneZone(zone)),
        appLockProvider.overrideWithValue(lock),
      ],
    );
    final trips = container.read(tripsRepositoryProvider);
    // Before anything can be removed and undone, so no photo an undo would bring back is lost.
    // Only with the bags read whole: an unreadable record reads as no bags, and every photo would go.
    if (trips.readableLuggages() case final luggages?) {
      unawaited(sweepItemPhotos(storage.itemPhotos, luggages));
      unawaited(container.read(claimPackStoreProvider).sweepClaimPack(luggages.map((l) => l.id)));
    } else {
      debugPrint('The bags couldn’t be read, so no photo is swept as unused.');
    }
    return container;
  }

  runApp(
    LockGate(
      lock: lock,
      appearance: Appearance.fromJson(storage.records.readJson(StorageKeys.appearance)),
      start: start,
      app: const LuggageApp(),
    ),
  );
}
