/// An encrypted backup file, to save anywhere, and to move every trip to
/// another phone, iPhone or Android.
///
/// It holds the trips with their lists, the bags and the items, with their
/// timestamps and tombstones, sealed with a passphrase: a key from Argon2id
/// over a fresh salt, then AES-256-GCM. Restoring merges it by last write
/// wins, so newer changes on the phone stay and deleted items don't come
/// back.
/// Photos, claim packs and tag guard records stay on the phone.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../../core/json.dart';
import '../../core/time.dart';
import 'records.dart';
import 'replica.dart';

const _app = 'bagtrail-backup';

/// The shortest passphrase a backup is sealed with.
const minPassphraseLength = 8;

/// How hard the passphrase is stretched: OWASP's lowest Argon2id setting,
/// 19 MiB and two passes, which takes a second or two on a phone.
class BackupKdf {
  const BackupKdf({this.memoryKib = 19456, this.iterations = 2, this.parallelism = 1});

  /// For tests: quick, and no use against a real attacker.
  static const fast = BackupKdf(memoryKib: 64, iterations: 1);

  /// The most a file may ask for: room above what the app writes, which
  /// has always been the default, and far below what would make opening a
  /// doctored file take a gigabyte of memory or minutes.
  static const maxMemoryKib = 64 * 1024;
  static const maxIterations = 4;
  static const maxParallelism = 4;

  final int memoryKib;
  final int iterations;
  final int parallelism;
}

/// Why a backup file couldn't be opened.
enum BackupProblem {
  /// Not a backup file.
  notABackup,

  /// From a newer version of the app.
  unsupported,

  /// The passphrase is wrong, or the file was changed.
  wrongPassphrase,
}

class BackupException implements Exception {
  const BackupException(this.problem);

  final BackupProblem problem;

  String get message => switch (problem) {
    BackupProblem.notABackup => 'That isn’t a Bagtrail backup file.',
    BackupProblem.unsupported => 'That backup is from a newer version of Bagtrail. Update the app and try again.',
    BackupProblem.wrongPassphrase => 'That passphrase doesn’t open this backup, or the file was changed.',
  };

  @override
  String toString() => message;
}

final _random = Random.secure();

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _unb64(String text) => base64Url.decode(base64Url.normalize(text));

Uint8List _bytes(int length) => Uint8List.fromList([for (var i = 0; i < length; i++) _random.nextInt(256)]);

/// The key [passphrase] gives with [salt], on a background isolate, as
/// Argon2id holds the CPU for a while.
Future<List<int>> _key(String passphrase, List<int> salt, BackupKdf kdf) => Isolate.run(() async {
  final argon = DartArgon2id(memory: kdf.memoryKib, iterations: kdf.iterations, parallelism: kdf.parallelism, hashLength: 32);
  final key = await argon.deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);
  return key.extractBytes();
});

final _aes = DartAesGcm(secretKeyLength: 32, nonceLength: 12);

/// The backup file of [records], sealed with [passphrase].
Future<String> sealBackup(List<BackupRecord> records, String passphrase, {required DateTime now, BackupKdf kdf = const BackupKdf()}) async {
  if (passphrase.length < minPassphraseLength) throw ArgumentError('A passphrase is at least $minPassphraseLength characters');
  final salt = _bytes(16);
  final nonce = _bytes(12);
  final plain = utf8.encode(
    jsonEncode({
      'exportedAt': isoString(now),
      'records': [for (final record in records) record.toJson()],
    }),
  );
  final box = await _aes.encrypt(plain, secretKey: SecretKey(await _key(passphrase, salt, kdf)), nonce: nonce, aad: utf8.encode(_app));
  return const JsonEncoder.withIndent('  ').convert({
    'app': _app,
    'v': 1,
    'exportedAt': isoString(now),
    'kdf': {
      'name': 'argon2id',
      'memoryKib': kdf.memoryKib,
      'iterations': kdf.iterations,
      'parallelism': kdf.parallelism,
      'salt': _b64(salt),
    },
    'cipher': {'name': 'aes-256-gcm', 'nonce': _b64(nonce)},
    'data': _b64([...box.cipherText, ...box.mac.bytes]),
  });
}

/// The records in the backup file [text], opened with [passphrase]. Throws
/// a [BackupException] for a file that isn't one, is from a newer version,
/// or doesn't open with it.
Future<List<BackupRecord>> openBackup(String text, String passphrase) async {
  final JsonMap file;
  try {
    file = asMap(jsonDecode(text)) ?? (throw const FormatException());
  } on FormatException {
    throw const BackupException(BackupProblem.notABackup);
  }
  if (file['app'] != _app) throw const BackupException(BackupProblem.notABackup);
  final kdf = asMap(file['kdf']);
  final cipher = asMap(file['cipher']);
  if (file['v'] != 1 || kdf?['name'] != 'argon2id' || cipher?['name'] != 'aes-256-gcm') {
    throw const BackupException(BackupProblem.unsupported);
  }
  final memory = asInt(kdf!['memoryKib']);
  final iterations = asInt(kdf['iterations']);
  final parallelism = asInt(kdf['parallelism']);
  final List<int> salt, nonce, data;
  try {
    salt = _unb64(asString(kdf['salt']) ?? '');
    nonce = _unb64(asString(cipher!['nonce']) ?? '');
    data = _unb64(asString(file['data']) ?? '');
  } on FormatException {
    throw const BackupException(BackupProblem.notABackup);
  }
  // Limits a doctored file can't push past, so opening it can't run out of memory.
  if (memory == null ||
      iterations == null ||
      parallelism == null ||
      memory > BackupKdf.maxMemoryKib ||
      iterations > BackupKdf.maxIterations ||
      parallelism > BackupKdf.maxParallelism ||
      iterations < 1 ||
      parallelism < 1 ||
      memory < 8 * parallelism) {
    throw const BackupException(BackupProblem.unsupported);
  }
  if (nonce.length != 12 || data.length < 16) throw const BackupException(BackupProblem.notABackup);
  final key = await _key(passphrase, salt, BackupKdf(memoryKib: memory, iterations: iterations, parallelism: parallelism));
  final List<int> plain;
  try {
    plain = await _aes.decrypt(
      SecretBox(data.sublist(0, data.length - 16), nonce: nonce, mac: Mac(data.sublist(data.length - 16))),
      secretKey: SecretKey(key),
      aad: utf8.encode(_app),
    );
  } on SecretBoxAuthenticationError {
    throw const BackupException(BackupProblem.wrongPassphrase);
  }
  final payload = asMap(jsonDecode(utf8.decode(plain))) ?? const {};
  return [for (final entry in asList(payload['records'])) ?BackupRecord.fromJson(entry)];
}

/// What a restore brought.
typedef RestoreResult = ({int trips, int bags, int items, int changed});

/// Merges [records] from a backup into [replica].
RestoreResult restoreBackup(Replica replica, List<BackupRecord> records) {
  final changed = replica.receive(records);
  int live(RecordKind kind) => records.where((r) => !r.deleted && RecordId.tryParse(r.id)?.kind == kind).length;
  return (trips: live(RecordKind.trip), bags: live(RecordKind.bag), items: live(RecordKind.item), changed: changed.length);
}
