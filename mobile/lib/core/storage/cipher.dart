/// How the app lock encrypts what the app keeps on the phone: each record
/// and each photo or video on its own, with AES-256-GCM under one data key.
///
/// Format: "LOE1", a 12-byte nonce, then the ciphertext with its 16-byte
/// tag. The file's label (a record's key, or a blob's folder and file name)
/// is the associated data, so one file can't be passed off as another.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

const _magic = [0x4c, 0x4f, 0x45, 0x31]; // "LOE1"
const _nonceBytes = 12;
const _tagBytes = 16;

/// The length of a data key, in bytes.
const dataKeyBytes = 32;

/// Files up to this size are encrypted where they are; larger ones, like
/// tag guard's clips, on a background isolate.
const _inlineLimit = 256 * 1024;

final _random = Random.secure();

/// [length] bytes from the secure random generator.
Uint8List randomBytes(int length) => Uint8List.fromList([for (var i = 0; i < length; i++) _random.nextInt(256)]);

final _aes = DartAesGcm(secretKeyLength: dataKeyBytes, nonceLength: _nonceBytes);

/// Whether [bytes] are an encrypted file: long enough, and starting with "LOE1".
bool isSealed(List<int> bytes) {
  if (bytes.length < _magic.length + _nonceBytes + _tagBytes) return false;
  for (var i = 0; i < _magic.length; i++) {
    if (bytes[i] != _magic[i]) return false;
  }
  return true;
}

Uint8List _seal(List<int> key, List<int> plain, List<int> aad, List<int> nonce) {
  final box = _aes.encryptSync(plain, secretKeyData: SecretKeyData(key), nonce: nonce, aad: aad);
  final cipherText = box.cipherText;
  return Uint8List(_magic.length + _nonceBytes + cipherText.length + _tagBytes)
    ..setAll(0, _magic)
    ..setAll(_magic.length, nonce)
    ..setAll(_magic.length + _nonceBytes, cipherText)
    ..setAll(_magic.length + _nonceBytes + cipherText.length, box.mac.bytes);
}

Uint8List _open(List<int> key, Uint8List sealed, List<int> aad) {
  if (!isSealed(sealed)) throw const FormatException('Not an encrypted file.');
  final tagAt = sealed.length - _tagBytes;
  final box = SecretBox(
    Uint8List.sublistView(sealed, _magic.length + _nonceBytes, tagAt),
    nonce: Uint8List.sublistView(sealed, _magic.length, _magic.length + _nonceBytes),
    mac: Mac(Uint8List.sublistView(sealed, tagAt)),
  );
  return Uint8List.fromList(_aes.decryptSync(box, secretKeyData: SecretKeyData(key), aad: aad));
}

/// Encrypts and decrypts with one data key.
class StorageCipher {
  StorageCipher(List<int> key) : _key = Uint8List.fromList(key) {
    if (key.length != dataKeyBytes) throw ArgumentError.value(key.length, 'key', 'A data key is $dataKeyBytes bytes');
  }

  final Uint8List _key;

  /// [plain] encrypted under a fresh nonce, bound to [label].
  Uint8List seal(List<int> plain, String label) => _seal(_key, plain, utf8.encode(label), randomBytes(_nonceBytes));

  /// The reverse of [seal]. Throws a [FormatException] for bytes that aren't
  /// encrypted, and a [SecretBoxAuthenticationError] for another key, another
  /// label or damaged bytes.
  Uint8List open(Uint8List sealed, String label) => _open(_key, sealed, utf8.encode(label));

  /// [seal], on a background isolate when [plain] is large.
  Future<Uint8List> sealAsync(Uint8List plain, String label) async {
    if (plain.length <= _inlineLimit) return seal(plain, label);
    final key = _key;
    final aad = utf8.encode(label);
    final nonce = randomBytes(_nonceBytes);
    return Isolate.run(() => _seal(key, plain, aad, nonce));
  }

  /// [open], on a background isolate when [sealed] is large.
  Future<Uint8List> openAsync(Uint8List sealed, String label) async {
    if (sealed.length <= _inlineLimit) return open(sealed, label);
    final key = _key;
    final aad = utf8.encode(label);
    return Isolate.run(() => _open(key, sealed, aad));
  }
}
