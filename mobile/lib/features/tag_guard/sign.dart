/// Signing seals on the phone, with no network. The phone makes one Ed25519
/// key, the first time something is sealed, and signs every seal with it.
///
/// What is signed is the 32 bytes of the seal's SHA-256, the same hash the
/// record shows as its fingerprint, with plain Ed25519 (RFC 8032). So
/// anyone can check a seal with openssl 3.0 or later:
///
/// ```text
/// openssl dgst -sha256 -binary -out record.sha256 record.json
/// openssl pkeyutl -verify -pubin -inkey key.pem -rawin -in record.sha256 -sigfile signature.bin
/// ```
///
/// A signature shows the sealed text hasn't changed since this phone signed
/// it. It doesn't show when: the time is the phone's own.
library;

import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/providers.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import 'models.dart';
import 'one_at_a_time.dart';
import 'seal.dart';
import 'sha256.dart';
import 'store.dart';

/// Where this phone's signing key is kept: the 32 bytes it is made from.
/// Tests use [MemorySigningKeyStore].
abstract interface class SigningKeyStore {
  /// The key, or null when there is none yet. Throws when the phone can't
  /// say, so a key that is there isn't replaced.
  Future<Uint8List?> read();

  Future<void> write(Uint8List seed);

  Future<void> delete();
}

/// The Keychain on iOS, readable only on this phone while it is unlocked
/// and never synced to iCloud; the Keystore on Android, whose files the
/// backup rules leave out (`res/xml/backup_rules.xml`).
class SecureSigningKeyStore implements SigningKeyStore {
  const SecureSigningKeyStore();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device, synchronizable: false),
  );

  static const _name = 'tag_guard_signing_key';

  @override
  Future<Uint8List?> read() async {
    final text = await _storage.read(key: _name);
    if (text == null) return null;
    try {
      final seed = base64.decode(text);
      return seed.length == GuardSigner.seedLength ? seed : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(Uint8List seed) => _storage.write(key: _name, value: base64.encode(seed));

  @override
  Future<void> delete() => _storage.delete(key: _name);
}

/// A key in memory, for tests.
class MemorySigningKeyStore implements SigningKeyStore {
  MemorySigningKeyStore([this.seed]);

  Uint8List? seed;

  @override
  Future<Uint8List?> read() async => seed;

  @override
  Future<void> write(Uint8List seed) async => this.seed = seed;

  @override
  Future<void> delete() async => seed = null;
}

final signingKeyStoreProvider = Provider<SigningKeyStore>((ref) => const SecureSigningKeyStore());

/// What comes before an Ed25519 public key's 32 bytes in its DER form (RFC 8410).
const _publicKeyPrefix = [0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00];

/// An Ed25519 public key's 32 bytes as the PEM text openssl reads.
String publicKeyPem(List<int> key) =>
    '-----BEGIN PUBLIC KEY-----\n${base64.encode([..._publicKeyPrefix, ...key])}\n-----END PUBLIC KEY-----\n';

/// SHA-256 of the key a PEM text holds, in its DER form, as openssl gives it
/// for the same key; empty when the text holds none.
String keyFingerprint(String pem) {
  final body = pem.split('\n').where((line) => !line.startsWith('-----')).join().replaceAll(RegExp(r'\s'), '');
  if (body.isEmpty) return '';
  try {
    return sha256HexSync(base64.decode(body));
  } on FormatException {
    return '';
  }
}

/// `3f2a 9c1d 77e0 12ab`: the start of [signature]'s key fingerprint, short
/// enough to compare by eye with the one in a message or on another phone.
String shortKey(SealSignature signature) => shortFingerprint(keyFingerprint(signature.publicKey));

/// Whether [item] is signed.
bool isSigned(Signable item) => item.signature != null;

/// Who signed [item], in a line for the traveller.
String signedLine(Signable item) {
  final signature = item.signature;
  return signature == null ? 'Not signed' : 'Signed on your phone · key ${shortKey(signature)}';
}

/// Whether [record] holds something sealed but not signed, or carousel
/// checks its arrival seal leaves out: the app was closed mid-way.
bool leftToSign(GuardRecord record) {
  final seal = currentSeal(record);
  return (seal != null && !isSigned(seal)) || _checksLeft(record);
}

bool _checksLeft(GuardRecord record) {
  final seal = record.arrivalSeal;
  return record.arrivals.isNotEmpty && (seal == null || !isSigned(seal) || !sealsEveryCheck(record));
}

/// The bytes of a hash in hex.
Uint8List _bytes(String hex) =>
    Uint8List.fromList([for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

typedef _PhoneKey = ({SimpleKeyPair pair, String pem});

/// Seals records and carousel checks, and signs them with this phone's key.
class GuardSigner {
  GuardSigner(this._keys, this._store, {this.now = DateTime.now});

  static const seedLength = 32;

  static final _ed25519 = DartEd25519();

  final SigningKeyStore _keys;
  final GuardStore _store;

  /// The clock, which tests fix.
  final DateTime Function() now;

  final _rest = OneAtATime<GuardRecord>();

  Future<_PhoneKey>? _key;

  /// This phone's key: the one kept, or a new one the first time. Signing
  /// never waits on the phone's secure storage working: when it can't be
  /// read or written, a new key signs for as long as the app runs. Each
  /// seal carries the public key it was signed with, so it still checks.
  Future<_PhoneKey> _phoneKey() => _key ??= () async {
    Uint8List? seed;
    var readable = true;
    try {
      seed = await _keys.read();
    } on Object catch (err) {
      readable = false;
      debugPrint('Could not read tag guard’s signing key: ${err.runtimeType}');
    }
    if (seed == null) {
      final random = Random.secure();
      seed = Uint8List.fromList([for (var i = 0; i < seedLength; i++) random.nextInt(256)]);
      try {
        if (readable) await _keys.write(seed);
      } on Object catch (err) {
        debugPrint('Could not keep tag guard’s signing key: ${err.runtimeType}');
      }
    }
    final pair = await _ed25519.newKeyPairFromSeed(seed);
    return (pair: pair, pem: publicKeyPem((await pair.extractPublicKey()).bytes));
  }();

  /// Signs the 32 bytes of [sha256], a hash in hex.
  Future<SealSignature> sign(String sha256) async {
    final key = await _phoneKey();
    final signature = await _ed25519.sign(_bytes(sha256), keyPair: key.pair);
    return SealSignature(signature: base64.encode(signature.bytes), publicKey: key.pem);
  }

  /// Forgets this phone's key and deletes it: for deleting everything the
  /// app keeps. Seals already made still check, with the public key they
  /// carry; the next one gets a new key.
  Future<void> deleteKey() async {
    _key = null;
    await _keys.delete();
  }

  /// Seals the record as it stands as its next version, and signs the seal.
  /// Throws a [GuardRecordError] when the record is already sealed.
  Future<GuardRecord> seal(Trip trip, List<Luggage> luggages, {PackedPhotoHashes packed = const {}, String? stage}) async {
    final draft = await sealRecord(trip, luggages, _store.getGuardRecord(trip.id), now: now(), packed: packed, stage: stage);
    return _store.addSeal(trip.id, draft, signature: await sign(draft.sha256));
  }

  /// Seals and signs the carousel checks the arrival seal leaves out, and
  /// signs a seal the app was closed before signing. Such a seal stays as it
  /// is, with the time it was made. One run goes at a time for a trip;
  /// checks made meanwhile share the one that follows.
  Future<GuardRecord> signRest(String tripId) => _rest.run(tripId, () => _signRest(tripId));

  Future<GuardRecord> _signRest(String tripId) async {
    final record = _store.getGuardRecord(tripId);
    final seal = currentSeal(record);
    if (seal != null && !isSigned(seal)) _store.signSeal(tripId, seal.version, await sign(seal.sha256));
    if (_checksLeft(record)) {
      final held = record.arrivalSeal;
      final next = held != null && sealsEveryCheck(record) ? held : await sealArrivals(record, now: now());
      final signature = await sign(next.sha256);
      // Nothing to seal any more when the record was deleted meanwhile.
      if (_store.getGuardRecord(tripId).arrivals.isNotEmpty) _store.setArrivalSeal(tripId, next.copyWith(signature: signature));
    }
    return _store.getGuardRecord(tripId);
  }
}

final guardSignerProvider = Provider<GuardSigner>(
  (ref) => GuardSigner(ref.watch(signingKeyStoreProvider), ref.watch(guardStoreProvider), now: ref.watch(clockProvider)),
);
