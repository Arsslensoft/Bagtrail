/// The app lock's keys: the PIN key, which needs the PIN and this phone's
/// device key, and the recovery key, which works on any phone.
/// See `docs/plans/done/app-lock.md`.
///
/// Post-quantum: the lock is symmetric throughout (AES-256-GCM, HKDF-SHA-256
/// and Argon2id), with no public-key step for Shor's algorithm to break.
/// Grover's search halves a key's strength, so every secret is 256 bits —
/// the data key, the device key, each wrapping key and the recovery code —
/// leaving 128 bits against a quantum computer.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../../core/json.dart';
import '../../core/storage/cipher.dart';

/// How hard Argon2id works on a PIN. Kept with the lock, so a later version
/// can raise it for new PINs and still open old ones.
class KdfParams {
  const KdfParams({required this.memory, required this.iterations, this.parallelism = 1});

  factory KdfParams.fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    return KdfParams(
      memory: asInt(map['memory']) ?? standard.memory,
      iterations: asInt(map['iterations']) ?? standard.iterations,
      parallelism: asInt(map['parallelism']) ?? standard.parallelism,
    );
  }

  /// About half a second on a phone: 46 MiB and two passes.
  static const standard = KdfParams(memory: 47104, iterations: 2);

  /// In KiB.
  final int memory;
  final int iterations;
  final int parallelism;

  JsonMap toJson() => {'memory': memory, 'iterations': iterations, 'parallelism': parallelism};
}

/// What a PIN may be: six digits, or a passcode of at least eight characters.
enum PinKind {
  digits,
  passcode;

  static PinKind? fromName(Object? name) => switch (name) {
    'digits' => digits,
    'passcode' => passcode,
    _ => null,
  };
}

/// The length of a PIN of digits.
const pinDigits = 6;

/// The shortest passcode.
const passcodeMinLength = 8;

/// What is wrong with [pin] as a [kind], in words, or null when it will do.
String? pinProblem(String pin, PinKind kind) => switch (kind) {
  PinKind.digits when !RegExp('^[0-9]{$pinDigits}\$').hasMatch(pin) => 'The PIN is $pinDigits digits.',
  PinKind.passcode when pin.length < passcodeMinLength => 'Use at least $passcodeMinLength characters.',
  PinKind.passcode when pin.trim().isEmpty => 'Use letters, digits or both.',
  _ => null,
};

/// The length of the salt for a PIN, and of the device key.
const saltBytes = 16;
const deviceKeyBytes = 32;

const _pinInfo = 'bagtrail app lock pin v1';
const _recoveryInfo = 'bagtrail app lock recovery v1';

/// What each wrapped data key is bound to.
const pinLabel = 'app-lock/pin';
const recoveryLabel = 'app-lock/recovery';

Future<Uint8List> _hkdf(List<int> secret, List<int> salt, String info) async {
  final key = await DartHkdf(
    hmac: DartHmac.sha256(),
    outputLength: dataKeyBytes,
  ).deriveKey(secretKey: SecretKey(secret), nonce: salt, info: utf8.encode(info));
  return Uint8List.fromList(key.bytes);
}

Future<Uint8List> _derivePinKey(String pin, List<int> salt, List<int> deviceKey, KdfParams params) async {
  final argon = DartArgon2id(parallelism: params.parallelism, memory: params.memory, iterations: params.iterations, hashLength: 32);
  final stretched = await argon.deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
  return _hkdf(await stretched.extractBytes(), deviceKey, _pinInfo);
}

/// The key that wraps the data key under [pin]: Argon2id over the PIN and
/// [salt], then HKDF-SHA-256 with the [deviceKey], so it can only be made
/// on this phone. Runs on a background isolate.
Future<Uint8List> derivePinKey(String pin, Uint8List salt, Uint8List deviceKey, KdfParams params) =>
    Isolate.run(() => _derivePinKey(pin, salt, deviceKey, params));

/// The key that wraps the data key under a recovery code's [secret]. The
/// secret is random, so it needs no stretching, and no device key, so it
/// opens a backup restored to another phone.
Future<Uint8List> deriveRecoveryKey(Uint8List secret) => _hkdf(secret, const [], _recoveryInfo);

/// [dataKey] encrypted with [wrappingKey], bound to [label].
Uint8List wrapKey(Uint8List dataKey, Uint8List wrappingKey, String label) => StorageCipher(wrappingKey).seal(dataKey, label);

/// The data key in [wrapped], or null when [wrappingKey] is the wrong one.
Uint8List? unwrapKey(Uint8List wrapped, Uint8List wrappingKey, String label) {
  try {
    return StorageCipher(wrappingKey).open(wrapped, label);
  } on SecretBoxAuthenticationError {
    return null;
  } on FormatException {
    return null;
  }
}

/// Crockford's Base32: no I, L, O or U, so the code reads aloud and copies by hand.
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// The length of a recovery code's secret: 256 bits, as long as the data
/// key it opens, so Grover's search leaves it 128 bits.
const recoverySecretBytes = 32;

/// The length of a recovery code, in letters and digits.
final recoveryCodeLength = (recoverySecretBytes * 8 / 5).ceil();

/// [secret] as a recovery code: 52 letters and digits, in groups of four.
String formatRecoveryCode(Uint8List secret) {
  final chars = StringBuffer();
  var buffer = 0;
  var bits = 0;
  for (final byte in secret) {
    buffer = (buffer << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      chars.write(_alphabet[(buffer >> bits) & 31]);
    }
  }
  if (bits > 0) chars.write(_alphabet[(buffer << (5 - bits)) & 31]);
  final text = chars.toString();
  return [for (var i = 0; i < text.length; i += 4) text.substring(i, i + 4 > text.length ? text.length : i + 4)].join('-');
}

/// The secret in a recovery code as typed: any case, with or without
/// spaces and dashes, and O, I and L read as 0, 1 and 1. Null when it
/// can't be one.
Uint8List? parseRecoveryCode(String code) {
  final cleaned = code.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');
  if (cleaned.length != recoveryCodeLength) return null;
  final bytes = <int>[];
  var buffer = 0;
  var bits = 0;
  for (final char in cleaned.split('')) {
    final value = _alphabet.indexOf(char);
    if (value < 0) return null;
    buffer = ((buffer << 5) | value) & 0xfff;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      bytes.add((buffer >> bits) & 0xff);
    }
  }
  return bytes.length == recoverySecretBytes ? Uint8List.fromList(bytes) : null;
}
