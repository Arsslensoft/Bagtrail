import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/report.dart';
import 'package:bagtrail/features/tag_guard/seal.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

/// Secure storage that can't be read or written, as on a phone whose Keystore is damaged.
class _BrokenKeyStore implements SigningKeyStore {
  _BrokenKeyStore({this.reads = false});

  /// Whether reading works, and says there is no key.
  final bool reads;
  int writes = 0;

  @override
  Future<Uint8List?> read() async => reads ? null : throw const FileSystemException('locked');

  @override
  Future<void> write(Uint8List seed) async {
    writes++;
    throw const FileSystemException('full');
  }

  @override
  Future<void> delete() async {}
}

/// The openssl on this machine, or null. Signing raw bytes from a file needs OpenSSL 3.0 or later, not LibreSSL.
String? _openssl() {
  try {
    final version = Process.runSync('openssl', ['version']).stdout as String;
    final major = RegExp(r'^OpenSSL (\d+)\.').firstMatch(version)?[1];
    return major != null && int.parse(major) >= 3 ? version.trim() : null;
  } on ProcessException {
    return null;
  }
}

/// The blocks to save in a report, by the file each is saved as.
Map<String, String> _files(String html) => {
  for (final match in RegExp(r'<h3>(?:[^<:]*: )?([\w.-]+)</h3>\n<pre>([^<]*)</pre>').allMatches(html)) match[1]!: match[2]!,
};

/// The commands of the report's step on the phone's signature, as a reader copies them.
String _signatureCommands(String html) =>
    RegExp(r'The phone’s signature:[\s\S]*?<pre>([^<]*)</pre>').firstMatch(html)![1]!.replaceAll('&gt;', '>');

void main() {
  late RecordStore records;
  late GuardStore store;
  late MemorySigningKeyStore keys;
  final trip = makeTrip(name: 'Lisbon');
  final luggages = [makeLuggage(id: 'bag-1', name: 'Big suitcase')];

  GuardSigner signerWith(SigningKeyStore keys) => GuardSigner(keys, store, now: () => testNow);

  setUp(() {
    records = RecordStore.memory({StorageKeys.tagGuard: '{}'});
    store = GuardStore(records, now: () => testNow);
    keys = MemorySigningKeyStore();
  });

  Future<bool> verifies(Signable item, String sha256) async {
    final signature = item.signature!;
    final key = base64.decode(signature.publicKey.split('\n')[1]).sublist(12);
    return DartEd25519().verify([
      for (var i = 0; i < 64; i += 2) int.parse(sha256.substring(i, i + 2), radix: 16),
    ], signature: Signature(base64.decode(signature.signature), publicKey: SimplePublicKey(key, type: KeyPairType.ed25519)));
  }

  group('the phone’s key', () {
    test('is made once, kept, and used again', () async {
      final first = await signerWith(keys).sign('ab' * 32);
      expect(keys.seed, hasLength(32));
      final kept = keys.seed;

      final again = await signerWith(keys).sign('ab' * 32);

      expect(again.publicKey, first.publicKey);
      expect(again.signature, first.signature);
      expect(keys.seed, kept);
      expect(jsonEncode(first.toJson()), isNot(contains(base64.encode(kept!))));
    });

    test('is one key for seals made at the same time', () async {
      final signer = signerWith(keys);
      final signatures = await Future.wait([signer.sign('ab' * 32), signer.sign('cd' * 32)]);
      expect(signatures.first.publicKey, signatures.last.publicKey);
    });

    test('signs with a new key for the run when it cannot be read, without writing over the one that may be there', () async {
      final broken = _BrokenKeyStore();
      final signer = signerWith(broken);

      final first = await signer.sign('ab' * 32);
      final second = await signer.sign('cd' * 32);

      expect(second.publicKey, first.publicKey);
      expect(broken.writes, 0);
    });

    test('signs when the new key cannot be kept', () async {
      final broken = _BrokenKeyStore(reads: true);
      expect((await signerWith(broken).sign('ab' * 32)).signature, isNotEmpty);
      expect(broken.writes, 1);
    });

    test('is a new one after it is deleted', () async {
      final signer = signerWith(keys);
      final before = await signer.sign('ab' * 32);
      await signer.deleteKey();
      expect(keys.seed, isNull);
      expect((await signer.sign('ab' * 32)).publicKey, isNot(before.publicKey));
    });

    test('is written as the PEM of RFC 8410’s own example', () {
      const pem = '-----BEGIN PUBLIC KEY-----\nMCowBQYDK2VwAyEAGb9ECWmEzf6FQbrBZ9w7lshQhqowtrbLDFw4rXAxZuE=\n-----END PUBLIC KEY-----\n';
      expect(publicKeyPem(base64.decode('Gb9ECWmEzf6FQbrBZ9w7lshQhqowtrbLDFw4rXAxZuE=')), pem);
      expect(keyFingerprint(pem), hasLength(64));
      expect(keyFingerprint('not a key'), isEmpty);
    });
  });

  group('sealing', () {
    test('signs the seal with it, at once and with no network', () async {
      store.selectBags('trip-1', ['bag-1']);

      final record = await signerWith(keys).seal(trip, luggages);

      final seal = record.seals.single;
      expect(await verifies(seal, seal.sha256), isTrue);
      expect(await verifies(seal, 'ab' * 32), isFalse);
      expect(signedLine(seal), 'Signed on your phone · key ${shortKey(seal.signature!)}');
      expect([for (final e in record.events) e.type], ['bags', 'sealed']);
      // As it is written and read back.
      final stored = asMap(asList(asMap(asMap(records.readJson(StorageKeys.tagGuard))!['trip-1'])!['seals']).single)!;
      expect(stored['phoneSignature'], {
        'algorithm': 'Ed25519',
        'signature': seal.signature!.signature,
        'publicKey': seal.signature!.publicKey,
      });
    });

    test('seals and signs the carousel checks, and keeps the seal each later check replaces', () async {
      store.selectBags('trip-1', ['bag-1']);
      final signer = signerWith(keys);
      await signer.seal(trip, luggages);
      store.addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.missing, luggageId: 'bag-1'));

      final first = await signer.signRest('trip-1');
      expect(await verifies(first.arrivalSeal!, first.arrivalSeal!.sha256), isTrue);
      expect(sealsEveryCheck(first), isTrue);
      expect(leftToSign(first), isFalse);
      expect(first.events.last.type, 'arrival-sealed');
      expect(first.events.last.data, {'sha256': first.arrivalSeal!.sha256});

      // Nothing new to seal.
      expect((await signer.signRest('trip-1')).events, hasLength(first.events.length));

      store.addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      final second = await signer.signRest('trip-1');
      expect(second.earlierArrivalSeals!.single.sha256, first.arrivalSeal!.sha256);
      expect(second.earlierArrivalSeals!.single.signature, isNotNull);
      expect(verifyChain(second.events).ok, isTrue);
    });

    test('signs a seal the app was closed before signing, with the time it was sealed', () async {
      store
        ..selectBags('trip-1', ['bag-1'])
        ..addSeal('trip-1', SealDraft(sealedAt: guardStamp, manifest: '{}', sha256: 'cd' * 32));
      expect(leftToSign(store.getGuardRecord('trip-1')), isTrue);

      final record = await signerWith(keys).signRest('trip-1');

      expect(await verifies(record.seals.single, 'cd' * 32), isTrue);
      expect(record.seals.single.sealedAt, guardStamp);
      expect([for (final e in record.events) e.type], ['bags', 'sealed', 'signed']);
    });

    test('brings back nothing of a record deleted while its checks are signed', () async {
      store
        ..selectBags('trip-1', ['bag-1'])
        ..addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      final signing = signerWith(keys).signRest('trip-1');
      store.deleteGuardRecord('trip-1');
      await signing;

      expect(store.guardRecordTripIds(), isEmpty);
    });
  });

  group('the report’s own steps, with the real openssl', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('tag-guard-openssl'));
    tearDown(() => dir.deleteSync(recursive: true));

    ({int exitCode, String output}) run(String commands) {
      final result = Process.runSync('sh', ['-ec', commands], workingDirectory: dir.path);
      return (exitCode: result.exitCode, output: '${result.stdout}${result.stderr}');
    }

    test('accept the signature, and refuse it once one byte changes', () async {
      store.selectBags('trip-1', ['bag-1']);
      final signer = signerWith(keys);
      await signer.seal(trip, luggages);
      store.addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      final record = await signer.signRest('trip-1');
      final html = buildReportHtml(
        seal: record.seals.single,
        history: record.seals,
        media: const {},
        arrivals: record.arrivals,
        arrivalSeal: record.arrivalSeal,
        events: record.events,
      );
      final files = _files(html);
      expect(files.keys, ['record.b64', 'signature.b64', 'key.pem', 'arrival.b64', 'arrival-signature.b64']);
      files.forEach((name, text) => File(p.join(dir.path, name)).writeAsStringSync('$text\n'));
      final commands = _signatureCommands(html);

      final accepted = run(commands);
      expect(accepted.output, contains('Signature Verified Successfully'));
      expect(accepted.exitCode, 0);
      // The sealed text is the one the seal fingerprinted.
      expect(File(p.join(dir.path, 'record.json')).readAsStringSync(), record.seals.single.manifest);
      // The key is the one the report and the message name.
      final key = keyFingerprint(record.seals.single.signature!.publicKey);
      expect(run('openssl pkey -pubin -in key.pem -outform DER | openssl dgst -sha256').output, contains(key));
      expect(html, contains('must give <code>$key</code>'));
      // The carousel checks' seal, with its own files.
      final arrival = commands.replaceAll('record.', 'arrival.').replaceAll('signature.', 'arrival-signature.');
      expect(run(arrival).output, contains('Signature Verified Successfully'));

      // One byte of the record.
      final bytes = base64.decode(files['record.b64']!);
      bytes[bytes.length ~/ 2] ^= 1;
      File(p.join(dir.path, 'record.b64')).writeAsStringSync('${base64.encode(bytes)}\n');
      final refused = run(commands);
      expect(refused.output, contains('Signature Verification Failure'));
      expect(refused.exitCode, isNot(0));

      // One byte of the signature.
      File(p.join(dir.path, 'record.b64')).writeAsStringSync('${files['record.b64']}\n');
      final signature = base64.decode(files['signature.b64']!);
      signature[10] ^= 1;
      File(p.join(dir.path, 'signature.b64')).writeAsStringSync('${base64.encode(signature)}\n');
      expect(run(commands).exitCode, isNot(0));
    });
  }, skip: _openssl() == null ? 'needs OpenSSL 3.0 or later' : false);
}
