import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/json.dart';

/// Wrong PINs in a row, and when the last one was.
typedef LockFailures = ({int count, DateTime? last});

/// What the app lock keeps out of the app's files: the device key, which
/// never leaves this phone, and the count of wrong PINs, so deleting a file
/// doesn't reset it. Tests use [MemoryDeviceSecrets].
abstract interface class DeviceSecrets {
  /// The device key, or null when there is none, or it can't be read.
  Future<Uint8List?> readDeviceKey();

  Future<void> writeDeviceKey(Uint8List key);

  Future<LockFailures> readFailures();

  Future<void> writeFailures(LockFailures failures);

  /// Removes everything the lock keeps here.
  Future<void> deleteAll();
}

/// The Keychain on iOS, readable only on this phone while it is unlocked
/// and never synced to iCloud; the Keystore on Android, whose files the
/// backup rules leave out (`res/xml/backup_rules.xml`).
class SecureDeviceSecrets implements DeviceSecrets {
  SecureDeviceSecrets()
    : _storage = const FlutterSecureStorage(
        iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device, synchronizable: false),
      );

  final FlutterSecureStorage _storage;

  static const _deviceKey = 'app_lock_device_key';
  static const _failures = 'app_lock_failures';

  @override
  Future<Uint8List?> readDeviceKey() async {
    try {
      final text = await _storage.read(key: _deviceKey);
      return text == null ? null : base64.decode(text);
    } catch (err) {
      debugPrint('Could not read the app lock’s device key: $err');
      return null;
    }
  }

  @override
  Future<void> writeDeviceKey(Uint8List key) => _storage.write(key: _deviceKey, value: base64.encode(key));

  @override
  Future<LockFailures> readFailures() async {
    try {
      final map = asMap(jsonDecode(await _storage.read(key: _failures) ?? '{}')) ?? const {};
      final last = asInt(map['last']);
      return (count: asInt(map['count']) ?? 0, last: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last));
    } catch (err) {
      debugPrint('Could not read the app lock’s wrong PINs: $err');
      return (count: 0, last: null);
    }
  }

  @override
  Future<void> writeFailures(LockFailures failures) =>
      _storage.write(key: _failures, value: jsonEncode({'count': failures.count, 'last': failures.last?.millisecondsSinceEpoch}));

  @override
  Future<void> deleteAll() async {
    await _storage.delete(key: _deviceKey);
    await _storage.delete(key: _failures);
  }
}

/// Secrets in memory, for tests and for builds without the lock.
class MemoryDeviceSecrets implements DeviceSecrets {
  Uint8List? deviceKey;
  LockFailures failures = (count: 0, last: null);

  @override
  Future<Uint8List?> readDeviceKey() async => deviceKey;

  @override
  Future<void> writeDeviceKey(Uint8List key) async => deviceKey = key;

  @override
  Future<LockFailures> readFailures() async => failures;

  @override
  Future<void> writeFailures(LockFailures failures) async => this.failures = failures;

  @override
  Future<void> deleteAll() async {
    deviceKey = null;
    failures = (count: 0, last: null);
  }
}
