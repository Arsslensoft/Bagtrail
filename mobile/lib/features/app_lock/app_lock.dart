/// The app lock: a PIN that keeps the app shut, and encrypts everything it
/// keeps on the phone while it is on. Off until the traveller turns it on.
/// See `docs/plans/done/app-lock.md`.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/cipher.dart';
import '../../core/storage/keys.dart';
import 'device_secrets.dart';
import 'keys.dart';
import 'lock_config.dart';

/// What a try with a PIN came to.
enum UnlockOutcome {
  unlocked,
  wrong,

  /// Too many wrong PINs: no try until [UnlockResult.wait] is over.
  waiting,

  /// Too many wrong PINs, with erasing on: the app's data is gone.
  erased,

  /// This phone has no device key, as after a backup is restored to it:
  /// only the recovery code opens the app.
  noDeviceKey,
}

class UnlockResult {
  const UnlockResult(this.outcome, {this.wait = Duration.zero, this.attemptsLeft});

  final UnlockOutcome outcome;

  /// How long until the next try.
  final Duration wait;

  /// Tries left before the next wait, or before the data is erased, whichever is sooner.
  final int? attemptsLeft;

  bool get ok => outcome == UnlockOutcome.unlocked;
}

/// Wrong PINs that cost nothing.
const freeAttempts = 5;

/// The wait after each wrong PIN past the free ones; the last repeats.
const failureWaits = [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 5), Duration(minutes: 15), Duration(hours: 1)];

/// Wrong PINs in a row that erase the data, when erasing is on.
const eraseAfterAttempts = 10;

final _stopwatch = Stopwatch()..start();

/// How long the app has run, by a clock that setting the date and time
/// doesn't move.
Duration appUptime() => _stopwatch.elapsed;

/// How long to wait after [count] wrong PINs in a row.
Duration waitAfterFailures(int count) =>
    count < freeAttempts ? Duration.zero : failureWaits[min(count - freeAttempts, failureWaits.length - 1)];

/// The lock's state, and everything that changes it. Widgets listen to it.
///
/// Opened in `main` before anything is read. While it is locked at start,
/// the encrypted records are sealed (`RecordStore`) and only the lock
/// screen shows. Locking again later covers the app rather than closing it,
/// so a photo being picked or a form half filled is still there after the
/// PIN; the data key stays in memory until the app is closed.
class AppLock extends ChangeNotifier {
  AppLock({
    required this._storage,
    required this._secrets,
    this._now = DateTime.now,
    this._uptime = appUptime,
    this._kdf = KdfParams.standard,
  }) : _file = LockConfigFile(_storage.lockFile);

  /// Reads the lock file and the secrets, before the first frame.
  static Future<AppLock> open({
    required AppStorage storage,
    required DeviceSecrets secrets,
    DateTime Function() now = DateTime.now,
    Duration Function() uptime = appUptime,
    KdfParams kdf = KdfParams.standard,
  }) async {
    final lock = AppLock(storage: storage, secrets: secrets, now: now, uptime: uptime, kdf: kdf);
    await lock._load();
    return lock;
  }

  final AppStorage _storage;
  final DeviceSecrets _secrets;
  final DateTime Function() _now;

  /// A clock that setting the time doesn't move, as [appUptime], for what
  /// is timed while the app runs.
  final Duration Function() _uptime;

  /// How hard new PINs are stretched.
  final KdfParams _kdf;
  final LockConfigFile _file;

  LockConfig? _config;
  bool _locked = false;
  bool _damaged = false;
  bool _hasDeviceKey = true;
  bool _mustChoosePin = false;
  LockFailures _failures = (count: 0, last: null);
  double? _progress;

  /// When the app went to the background, by both clocks.
  ({DateTime wall, Duration uptime})? _backgroundSince;

  /// When the wait after the last wrong PIN is over, by [_uptime].
  Duration? _waitEnds;

  /// The data key, once a PIN or the recovery code gave it.
  Uint8List? _dataKey;

  Future<void> _load() async {
    switch (await _file.read()) {
      case LockOff():
        if (_storage.records.hasSealed) {
          // Encrypted records, and no lock to open them with.
          _damaged = true;
          _locked = true;
        } else if (await _secrets.readDeviceKey() != null) {
          // Left by an earlier install: the Keychain outlives the app on iOS.
          await _secrets.deleteAll();
        }
      case LockFound(:final config):
        _config = config;
        _locked = true;
        _hasDeviceKey = await _secrets.readDeviceKey() != null;
        _failures = await _secrets.readFailures();
        _resumeWait();
        // Files made for sharing are never encrypted: none outlive the app.
        await _storage.deleteSharedFiles();
      case LockDamaged():
        _damaged = true;
        _locked = true;
    }
  }

  /// Whether the lock is on.
  bool get enabled => _config != null;

  /// Whether the lock screen is up.
  bool get locked => _locked;

  /// Whether the lock's settings are lost or unreadable, so only erasing
  /// everything opens the app again.
  bool get damaged => _damaged;

  /// Whether a PIN can open the app on this phone. Without the device key
  /// only the recovery code can.
  bool get canUsePin => _hasDeviceKey;

  bool get hasRecoveryCode => _config?.recoveryWrapped != null;

  /// Whether the recovery code opened the app, and a new PIN has to be
  /// chosen before going on.
  bool get mustChoosePin => _mustChoosePin;

  PinKind get kind => _config?.kind ?? PinKind.digits;

  Duration get autoLock => _config?.autoLock ?? autoLockChoices[1];

  bool get eraseAfterFailures => _config?.eraseAfterFailures ?? false;

  /// How far the switch between plain and encrypted files is, from 0 to 1,
  /// while one runs.
  double? get progress => _progress;

  /// Whether turning the lock off stopped with files still encrypted, so
  /// it is still on, with its keys, until it is turned off again.
  bool get offUnfinished => _config?.phase == LockPhase.decrypting && _progress == null;

  /// Whether turning the lock on stopped with files still plain, so the
  /// lock is on but they can be read without it, until the switch is
  /// finished at the next unlock.
  bool get onUnfinished => _config?.phase == LockPhase.encrypting && _progress == null;

  int get failureCount => _failures.count;

  /// How long until the next try with a PIN, by a clock that setting the
  /// time doesn't move, so a clock set forward doesn't end the wait.
  Duration get waitLeft {
    final ends = _waitEnds;
    if (ends == null) return Duration.zero;
    final left = ends - _uptime();
    return left.isNegative ? Duration.zero : left;
  }

  /// Takes up the wait after the last wrong PIN as the app starts, when
  /// only the wall clock says when that was: what is left of it, or all of
  /// it when the clock is now before that PIN, as when it was set back.
  void _resumeWait() {
    final wait = waitAfterFailures(_failures.count);
    final last = _failures.last;
    if (wait == Duration.zero || last == null) return;
    final since = _now().difference(last);
    final left = since.isNegative ? wait : wait - since;
    if (left > Duration.zero) _waitEnds = _uptime() + left;
  }

  /// Tries left before a wait, or before the data is erased.
  int get attemptsLeft {
    final count = _failures.count;
    final beforeWait = count < freeAttempts ? freeAttempts - count : 1;
    return eraseAfterFailures ? min(beforeWait, max(eraseAfterAttempts - count, 0)) : beforeWait;
  }

  void _setProgress(int done, int total) {
    _progress = total == 0 ? 1 : done / total;
    notifyListeners();
  }

  /// Turns the lock on with [pin]: makes the keys, keeps the lock file, and
  /// encrypts every record, photo and video, calling [onProgress] as it
  /// goes. [recoverySecret], from [newRecoverySecret], opens the app if the
  /// PIN is lost; the traveller has seen it before this runs. Throws a
  /// [StillPlainError] when a file couldn't be encrypted: the lock is on
  /// all the same, and [onUnfinished] until the next unlock encrypts it.
  Future<void> enable(String pin, PinKind kind, {required Uint8List recoverySecret}) async {
    if (enabled) throw StateError('The app lock is already on.');
    if (pinProblem(pin, kind) case final problem?) throw ArgumentError(problem);
    final dataKey = randomBytes(dataKeyBytes);
    final deviceKey = randomBytes(deviceKeyBytes);
    await _secrets.deleteAll();
    await _secrets.writeDeviceKey(deviceKey);
    final salt = randomBytes(saltBytes);
    final pinKey = await derivePinKey(pin, salt, deviceKey, _kdf);
    final recoveryKey = await deriveRecoveryKey(recoverySecret);
    _config = LockConfig(
      phase: LockPhase.encrypting,
      kind: kind,
      salt: salt,
      kdf: _kdf,
      pinWrapped: wrapKey(dataKey, pinKey, pinLabel),
      recoveryWrapped: wrapKey(dataKey, recoveryKey, recoveryLabel),
    );
    // Before any file is encrypted, so a switch cut off part way is finished at the next start.
    await _file.write(_config!);
    _dataKey = dataKey;
    _hasDeviceKey = true;
    _failures = (count: 0, last: null);
    _waitEnds = null;
    notifyListeners();
    // Only here, in settings, where no photo being picked is on its way to the app.
    await _storage.deletePluginCaches();
    await _finishTurningOn(StorageCipher(dataKey));
  }

  /// Throws a [StillPlainError] while a file is still plain: the lock file
  /// stays in its encrypting phase, so the next unlock tries again, and
  /// nothing says everything is encrypted before it is.
  Future<void> _finishTurningOn(StorageCipher cipher) async {
    try {
      try {
        await _storage.encryptAll(cipher, onProgress: _setProgress);
      } finally {
        // Plain copies, which nothing encrypts: they go either way.
        await _storage.deleteSharedFiles();
      }
      _config = _config!.copyWith(phase: LockPhase.on);
      await _file.write(_config!);
    } finally {
      _progress = null;
      notifyListeners();
    }
  }

  /// Turns the lock off once [pin] is right: decrypts everything, then
  /// removes the lock file and the secrets.
  Future<UnlockResult> disable(String pin) async {
    final (key, result) = await _tryPin(pin);
    if (key == null) return result;
    _config = _config!.copyWith(phase: LockPhase.decrypting);
    await _file.write(_config!);
    await _finishTurningOff(StorageCipher(key));
    return result;
  }

  /// Throws a [StillEncryptedError] while a file is still encrypted: the
  /// lock file and the keys stay, so nothing is left that only they open,
  /// and turning the lock off again carries on from here.
  Future<void> _finishTurningOff(StorageCipher cipher) async {
    try {
      await _storage.decryptAll(cipher, onProgress: _setProgress);
      await _file.delete();
      await _secrets.deleteAll();
      _config = null;
      _dataKey = null;
      _locked = false;
    } finally {
      _progress = null;
      notifyListeners();
    }
  }

  /// Opens the app with [pin]. A switch cut off part way is finished first.
  Future<UnlockResult> unlock(String pin) async {
    final (key, result) = await _tryPin(pin);
    if (key != null) await _open(key);
    return result;
  }

  /// Opens the data with a recovery code. The lock screen stays up until a
  /// new PIN is chosen ([mustChoosePin], [setPin]). False when the code is
  /// wrong. Codes are too
  /// long to guess, so wrong ones don't count as wrong PINs.
  Future<bool> unlockWithRecovery(String code) async {
    final secret = parseRecoveryCode(code);
    final wrapped = _config?.recoveryWrapped;
    if (secret == null || wrapped == null) return false;
    final key = unwrapKey(wrapped, await deriveRecoveryKey(secret), recoveryLabel);
    if (key == null) return false;
    await _clearFailures();
    _mustChoosePin = true;
    await _open(key);
    return true;
  }

  Future<void> _open(Uint8List dataKey) async {
    _dataKey = dataKey;
    final cipher = StorageCipher(dataKey);
    await _storage.unlock(cipher);
    switch (_config?.phase) {
      case LockPhase.encrypting:
        try {
          await _finishTurningOn(cipher);
        } on StillPlainError catch (err) {
          // The app opens all the same, still finishing the switch at the next unlock.
          debugPrint('Could not finish turning the lock on: $err');
        }
      case LockPhase.decrypting:
        try {
          await _finishTurningOff(cipher);
        } on StillEncryptedError catch (err) {
          // The app opens all the same, with the lock still on.
          debugPrint('Could not finish turning the lock off: $err');
        }
      case LockPhase.on || null:
        break;
    }
    // Turned off while finishing a switch: there is no PIN to choose.
    if (!enabled) _mustChoosePin = false;
    _locked = _mustChoosePin;
    notifyListeners();
  }

  /// The data key for [pin], or null with why not. Counts wrong PINs, and
  /// erases the data after too many when the traveller asked for that.
  Future<(Uint8List?, UnlockResult)> _tryPin(String pin) async {
    final config = _config;
    if (config == null) throw StateError('The app lock is off.');
    final wait = waitLeft;
    if (wait > Duration.zero) return (null, UnlockResult(UnlockOutcome.waiting, wait: wait));
    final deviceKey = await _secrets.readDeviceKey();
    if (deviceKey == null) {
      _hasDeviceKey = false;
      notifyListeners();
      return (null, const UnlockResult(UnlockOutcome.noDeviceKey));
    }
    final key = unwrapKey(config.pinWrapped, await derivePinKey(pin, config.salt, deviceKey, config.kdf), pinLabel);
    if (key != null) {
      await _clearFailures();
      return (key, const UnlockResult(UnlockOutcome.unlocked));
    }
    _failures = (count: _failures.count + 1, last: _now());
    _waitEnds = _uptime() + waitAfterFailures(_failures.count);
    await _secrets.writeFailures(_failures);
    if (config.eraseAfterFailures && _failures.count >= eraseAfterAttempts) {
      await erase();
      return (null, const UnlockResult(UnlockOutcome.erased));
    }
    notifyListeners();
    return (null, UnlockResult(UnlockOutcome.wrong, wait: waitLeft, attemptsLeft: attemptsLeft));
  }

  Future<void> _clearFailures() async {
    _waitEnds = null;
    if (_failures.count == 0) return;
    _failures = (count: 0, last: null);
    await _secrets.writeFailures(_failures);
  }

  /// Whether [pin] is the PIN, counted as a try like any other.
  Future<UnlockResult> checkPin(String pin) async => (await _tryPin(pin)).$2;

  /// Sets a new PIN while the app is open: after [checkPin], or after the
  /// recovery code. Makes a new device key if this phone has none.
  Future<void> setPin(String pin, PinKind kind) async {
    final dataKey = _dataKey;
    final config = _config;
    if (dataKey == null || config == null) throw StateError('The app lock is not open.');
    if (pinProblem(pin, kind) case final problem?) throw ArgumentError(problem);
    var deviceKey = await _secrets.readDeviceKey();
    if (deviceKey == null) {
      deviceKey = randomBytes(deviceKeyBytes);
      await _secrets.writeDeviceKey(deviceKey);
    }
    final salt = randomBytes(saltBytes);
    final pinKey = await derivePinKey(pin, salt, deviceKey, _kdf);
    _config = config.copyWith(kind: kind, salt: salt, kdf: _kdf, pinWrapped: wrapKey(dataKey, pinKey, pinLabel));
    await _file.write(_config!);
    _hasDeviceKey = true;
    if (_mustChoosePin) {
      _mustChoosePin = false;
      _locked = false;
    }
    notifyListeners();
  }

  /// Replaces the recovery code with [secret], from [newRecoverySecret], so
  /// the old one stops working. Only while the app is open, after [checkPin].
  Future<void> replaceRecovery(Uint8List secret) async {
    final dataKey = _dataKey;
    final config = _config;
    if (dataKey == null || config == null) throw StateError('The app lock is not open.');
    _config = config.copyWith(recoveryWrapped: wrapKey(dataKey, await deriveRecoveryKey(secret), recoveryLabel));
    await _file.write(_config!);
    notifyListeners();
  }

  Future<void> setAutoLock(Duration after) => _update(_config?.copyWith(autoLock: after));

  Future<void> setEraseAfterFailures(bool erase) => _update(_config?.copyWith(eraseAfterFailures: erase));

  Future<void> _update(LockConfig? config) async {
    if (config == null) return;
    _config = config;
    await _file.write(config);
    notifyListeners();
  }

  /// Puts the lock screen up.
  void lockNow() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  /// The app went to the background: locks it now, or notes when, for
  /// [returnedToForeground].
  void wentToBackground() {
    if (!enabled || _locked) return;
    if (autoLock == Duration.zero) return lockNow();
    _backgroundSince ??= (wall: _now(), uptime: _uptime());
  }

  /// Locks the app if it was away for [autoLock] or longer. Back to a
  /// locked app, deletes the files made for sharing: only now, as on
  /// Android another app may still have been reading one while this one
  /// was away.
  void returnedToForeground() {
    final since = _backgroundSince;
    _backgroundSince = null;
    if (since != null) {
      final away = _now().difference(since.wall);
      // Long enough by either clock: the steady one, which setting the time
      // doesn't move, or the wall clock, which also counts time the phone
      // slept. A wall clock that went back is as good as long enough.
      if (_uptime() - since.uptime >= autoLock || away >= autoLock || away.isNegative) lockNow();
    }
    if (_locked) unawaited(_storage.deleteSharedFiles());
  }

  /// Deletes everything the app keeps but its look, and turns the lock off:
  /// for a forgotten PIN, damaged lock settings, or too many wrong PINs.
  Future<void> erase() async {
    await _storage.records.clear(keep: StorageKeys.keptOnDelete);
    for (final job in [
      _storage.itemPhotos.deleteAll,
      _storage.claimPhotos.deleteAll,
      _storage.guardPhotos.deleteAll,
      _storage.guardVideos.deleteAll,
      _storage.deleteSharedFiles,
      _storage.deletePluginCaches,
    ]) {
      try {
        await job();
      } catch (err) {
        debugPrint('Could not delete while erasing: $err');
      }
    }
    await turnOffAfterDelete();
  }

  /// Turns the lock off once the data it protected is deleted, as "Delete
  /// all data" in settings does.
  Future<void> turnOffAfterDelete() async {
    await _file.delete();
    await _secrets.deleteAll();
    _storage.forgetKey();
    _config = null;
    _dataKey = null;
    _locked = false;
    _damaged = false;
    _hasDeviceKey = true;
    _mustChoosePin = false;
    _failures = (count: 0, last: null);
    _waitEnds = null;
    notifyListeners();
  }
}

/// A new recovery code's secret, to show with [formatRecoveryCode].
Uint8List newRecoverySecret() => randomBytes(recoverySecretBytes);

/// The app lock: opened in `main` and passed in with an override. Off,
/// with its secrets in memory, in tests that don't.
final appLockProvider = Provider<AppLock>((ref) {
  final lock = AppLock(storage: ref.watch(appStorageProvider), secrets: MemoryDeviceSecrets(), now: ref.watch(clockProvider));
  ref.onDispose(lock.dispose);
  return lock;
});
