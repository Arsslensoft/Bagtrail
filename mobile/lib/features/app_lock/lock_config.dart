import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/json.dart';
import 'keys.dart';

/// Where the switch between plain and encrypted files stands. A switch cut
/// off part way carries on at the next unlock.
enum LockPhase {
  /// Turning on: some files may still be plain.
  encrypting,
  on,

  /// Turning off: some files may still be encrypted.
  decrypting;

  static LockPhase? fromName(Object? name) => switch (name) {
    'encrypting' => encrypting,
    'on' => on,
    'decrypting' => decrypting,
    _ => null,
  };
}

/// How long the app may stay in the background before it locks itself.
const autoLockChoices = [Duration.zero, Duration(minutes: 1), Duration(minutes: 5)];

/// The app lock's settings, kept in plain text in `bagtrail-lock.json`.
/// Its being there means the lock is on.
class LockConfig {
  const LockConfig({
    required this.phase,
    required this.kind,
    required this.salt,
    required this.kdf,
    required this.pinWrapped,
    required this.recoveryWrapped,
    this.autoLock = const Duration(minutes: 1),
    this.eraseAfterFailures = false,
  });

  /// Null when [json] isn't a lock this version can open.
  static LockConfig? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null || asInt(map['version']) != version) return null;
    final pin = asMap(map['pin']) ?? const {};
    final phase = LockPhase.fromName(map['phase']);
    final kind = PinKind.fromName(pin['kind']);
    final salt = _bytes(pin['salt']);
    final pinWrapped = _bytes(pin['key']);
    if (phase == null || kind == null || salt == null || pinWrapped == null) return null;
    return LockConfig(
      phase: phase,
      kind: kind,
      salt: salt,
      kdf: KdfParams.fromJson(pin['kdf']),
      pinWrapped: pinWrapped,
      recoveryWrapped: _bytes(asMap(map['recovery'])?['key']),
      autoLock: Duration(seconds: asInt(map['autoLockSeconds']) ?? 60),
      eraseAfterFailures: asBool(map['eraseAfterFailures']) ?? false,
    );
  }

  static const version = 1;

  final LockPhase phase;
  final PinKind kind;

  /// Argon2id's salt for the PIN.
  final Uint8List salt;
  final KdfParams kdf;

  /// The data key, wrapped with the PIN key.
  final Uint8List pinWrapped;

  /// The data key, wrapped with the recovery key. Null without one.
  final Uint8List? recoveryWrapped;

  final Duration autoLock;

  /// Whether ten wrong PINs in a row erase the app's data.
  final bool eraseAfterFailures;

  static Uint8List? _bytes(Object? value) {
    final text = asText(value);
    if (text == null) return null;
    try {
      return base64.decode(text);
    } on FormatException {
      return null;
    }
  }

  JsonMap toJson() => {
    'version': version,
    'phase': phase.name,
    'pin': {'kind': kind.name, 'salt': base64.encode(salt), 'kdf': kdf.toJson(), 'key': base64.encode(pinWrapped)},
    if (recoveryWrapped case final key?) 'recovery': {'key': base64.encode(key)},
    'autoLockSeconds': autoLock.inSeconds,
    'eraseAfterFailures': eraseAfterFailures,
  };

  LockConfig copyWith({
    LockPhase? phase,
    PinKind? kind,
    Uint8List? salt,
    KdfParams? kdf,
    Uint8List? pinWrapped,
    Uint8List? recoveryWrapped,
    Duration? autoLock,
    bool? eraseAfterFailures,
  }) => LockConfig(
    phase: phase ?? this.phase,
    kind: kind ?? this.kind,
    salt: salt ?? this.salt,
    kdf: kdf ?? this.kdf,
    pinWrapped: pinWrapped ?? this.pinWrapped,
    recoveryWrapped: recoveryWrapped ?? this.recoveryWrapped,
    autoLock: autoLock ?? this.autoLock,
    eraseAfterFailures: eraseAfterFailures ?? this.eraseAfterFailures,
  );
}

/// What reading the lock file found.
sealed class LockFileState {
  const LockFileState();
}

/// No lock file: the lock is off.
class LockOff extends LockFileState {
  const LockOff();
}

class LockFound extends LockFileState {
  const LockFound(this.config);

  final LockConfig config;
}

/// A lock file that can't be read, or is from a newer version.
class LockDamaged extends LockFileState {
  const LockDamaged();
}

/// The lock file, or a value in memory for tests.
class LockConfigFile {
  LockConfigFile(this._file);

  final File? _file;
  LockConfig? _memory;

  Future<LockFileState> read() async {
    final file = _file;
    if (file == null) {
      final config = _memory;
      return config == null ? const LockOff() : LockFound(config);
    }
    if (!await file.exists()) return const LockOff();
    try {
      final config = LockConfig.fromJson(jsonDecode(await file.readAsString()));
      return config == null ? const LockDamaged() : LockFound(config);
    } catch (_) {
      return const LockDamaged();
    }
  }

  /// Writes a temp file and renames it over the lock file, so it is never torn.
  Future<void> write(LockConfig config) async {
    final file = _file;
    if (file == null) {
      _memory = config;
      return;
    }
    final temp = File('${file.path}.tmp');
    await temp.parent.create(recursive: true);
    await temp.writeAsString(jsonEncode(config.toJson()), flush: true);
    await temp.rename(file.path);
  }

  Future<void> delete() async {
    _memory = null;
    final file = _file;
    if (file == null) return;
    try {
      await file.delete();
    } on FileSystemException {
      // Already gone.
    }
  }
}
