import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/cipher.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/app_lock/lock_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fast = KdfParams(memory: 64, iterations: 1);
  final salt = Uint8List.fromList(List.filled(saltBytes, 1));
  final deviceKey = Uint8List.fromList(List.filled(deviceKeyBytes, 2));

  group('recovery codes', () {
    final secret = Uint8List.fromList(List.generate(recoverySecretBytes, (i) => i * 17));

    test('are 52 letters and digits in groups of four, and read back', () {
      final code = formatRecoveryCode(secret);
      expect(code, matches(RegExp(r'^([0-9A-Z]{4}-){12}[0-9A-Z]{4}$')));
      expect(code, isNot(matches(RegExp('[ILOU]'))));
      expect(parseRecoveryCode(code), secret);
    });

    test('read as typed: any case, spaces for dashes, O, I and L for 0, 1 and 1', () {
      final code = formatRecoveryCode(secret);
      final typed = code.toLowerCase().replaceAll('-', ' ').replaceAll('0', 'o').replaceAll('1', 'l');
      expect(parseRecoveryCode(typed), secret);
    });

    test('refuse a code of the wrong length or with letters it never uses', () {
      final code = formatRecoveryCode(secret).replaceAll('-', '');
      expect(parseRecoveryCode(code.substring(1)), isNull);
      expect(parseRecoveryCode('${code.substring(1)}U'), isNull);
      expect(parseRecoveryCode(''), isNull);
    });
  });

  test('every secret is 256 bits, so Grover’s search leaves 128', () async {
    expect(recoverySecretBytes * 8, 256);
    expect(deviceKeyBytes * 8, 256);
    expect(dataKeyBytes * 8, 256);
    expect((await derivePinKey('123456', salt, deviceKey, fast)).length * 8, 256);
    expect((await deriveRecoveryKey(Uint8List(recoverySecretBytes))).length * 8, 256);
  });

  test('a PIN is six digits, a passcode at least eight characters', () {
    expect(pinProblem('123456', PinKind.digits), isNull);
    expect(pinProblem('12345', PinKind.digits), isNotNull);
    expect(pinProblem('12345a', PinKind.digits), isNotNull);
    expect(pinProblem('correct horse', PinKind.passcode), isNull);
    expect(pinProblem('short', PinKind.passcode), isNotNull);
    expect(pinProblem('        ', PinKind.passcode), isNotNull);
  });

  test('the PIN key needs the PIN, the salt and the device key', () async {
    final key = await derivePinKey('123456', salt, deviceKey, fast);
    expect(key, hasLength(32));
    expect(await derivePinKey('123456', salt, deviceKey, fast), key);
    expect(await derivePinKey('123457', salt, deviceKey, fast), isNot(key));
    expect(await derivePinKey('123456', Uint8List(saltBytes), deviceKey, fast), isNot(key));
    expect(await derivePinKey('123456', salt, Uint8List(deviceKeyBytes), fast), isNot(key));
  });

  test('a wrapped key opens only with its wrapping key and label', () async {
    final dataKey = Uint8List.fromList(List.generate(32, (i) => i));
    final pinKey = await derivePinKey('123456', salt, deviceKey, fast);
    final wrapped = wrapKey(dataKey, pinKey, pinLabel);
    expect(unwrapKey(wrapped, pinKey, pinLabel), dataKey);
    expect(unwrapKey(wrapped, await derivePinKey('000000', salt, deviceKey, fast), pinLabel), isNull);
    expect(unwrapKey(wrapped, pinKey, recoveryLabel), isNull);
  });

  test('the lock settings round-trip through JSON, and a newer version is refused', () {
    final config = LockConfig(
      phase: LockPhase.on,
      kind: PinKind.passcode,
      salt: salt,
      kdf: fast,
      pinWrapped: Uint8List.fromList([1, 2, 3]),
      recoveryWrapped: Uint8List.fromList([4, 5]),
      autoLock: Duration.zero,
      eraseAfterFailures: true,
    );
    final read = LockConfig.fromJson(jsonDecode(jsonEncode(config.toJson())))!;
    expect(read.phase, LockPhase.on);
    expect(read.kind, PinKind.passcode);
    expect(read.salt, salt);
    expect(read.kdf.memory, 64);
    expect(read.pinWrapped, [1, 2, 3]);
    expect(read.recoveryWrapped, [4, 5]);
    expect(read.autoLock, Duration.zero);
    expect(read.eraseAfterFailures, isTrue);

    expect(LockConfig.fromJson({...config.toJson(), 'version': 2}), isNull);
    expect(LockConfig.fromJson({'version': 1}), isNull);
  });
}
