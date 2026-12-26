import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/cipher.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = List.generate(dataKeyBytes, (i) => i);
  final cipher = StorageCipher(key);

  test('round-trips, with the LOE1 header, a nonce and a tag', () {
    final sealed = cipher.seal(utf8.encode('[{"id":"t1"}]'), 'trips_data');
    expect(ascii.decode(sealed.sublist(0, 4)), 'LOE1');
    expect(sealed.length, 4 + 12 + 13 + 16);
    expect(isSealed(sealed), isTrue);
    expect(utf8.decode(cipher.open(sealed, 'trips_data')), '[{"id":"t1"}]');
  });

  test('uses a fresh nonce each time', () {
    final a = cipher.seal(utf8.encode('same'), 'k');
    final b = cipher.seal(utf8.encode('same'), 'k');
    expect(a, isNot(b));
  });

  test('refuses another label, so files can’t be swapped', () {
    final sealed = cipher.seal(utf8.encode('secret'), 'trips_data');
    expect(() => cipher.open(sealed, 'luggages_data'), throwsA(isA<SecretBoxAuthenticationError>()));
  });

  test('refuses another key and damaged bytes', () {
    final sealed = cipher.seal(utf8.encode('secret'), 'k');
    final other = StorageCipher(List.filled(dataKeyBytes, 7));
    expect(() => other.open(sealed, 'k'), throwsA(isA<SecretBoxAuthenticationError>()));
    final damaged = Uint8List.fromList(sealed)..[20] ^= 1;
    expect(() => cipher.open(damaged, 'k'), throwsA(isA<SecretBoxAuthenticationError>()));
  });

  test('tells plain files from encrypted ones', () {
    expect(isSealed(utf8.encode('[{"id":"t1"}]')), isFalse);
    expect(isSealed([0xff, 0xd8, 0xff, 0xe0, ...List.filled(40, 0)]), isFalse);
    expect(isSealed(utf8.encode('LOE1')), isFalse, reason: 'too short to hold a nonce and tag');
    expect(() => cipher.open(Uint8List.fromList(utf8.encode('{"plain":true}')), 'k'), throwsFormatException);
  });

  test('encrypts large files on a background isolate, in the same format', () async {
    final big = Uint8List.fromList(List.generate(300 * 1024, (i) => i % 251));
    final sealed = await cipher.sealAsync(big, 'tag-guard-video/v1.mp4');
    expect(isSealed(sealed), isTrue);
    expect(cipher.open(sealed, 'tag-guard-video/v1.mp4'), big);
    expect(await cipher.openAsync(sealed, 'tag-guard-video/v1.mp4'), big);
  });

  test('takes only a 32-byte key', () {
    expect(() => StorageCipher(List.filled(16, 0)), throwsArgumentError);
  });
}
