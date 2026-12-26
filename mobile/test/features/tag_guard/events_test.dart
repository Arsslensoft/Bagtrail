import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/hash.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/sha256.dart';
import 'package:flutter_test/flutter_test.dart';

GuardEvent _withData(GuardEvent e, Map<String, Object?> data) =>
    GuardEvent(seq: e.seq, at: e.at, type: e.type, data: data, prev: e.prev, hash: e.hash);

GuardEvent _withHash(GuardEvent e, String hash) => GuardEvent(seq: e.seq, at: e.at, type: e.type, data: e.data, prev: e.prev, hash: hash);

void main() {
  group('sha256HexSync', () {
    test('matches the FIPS 180-2 test vectors', () {
      expect(sha256HexSync(''), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256HexSync('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(
        sha256HexSync('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('agrees with sha256Hex across block boundaries and non-ASCII text', () async {
      for (final text in ['x' * 55, 'x' * 56, 'x' * 64, 'x' * 1000, 'Zürich → 東京 ✈']) {
        expect(sha256HexSync(text), await sha256Hex(text));
      }
      final bytes = Uint8List.fromList([for (var i = 0; i < 300; i++) (i * 37) % 256]);
      expect(sha256HexSync(bytes), await sha256Hex(bytes));
    });

    test('hashes large inputs off the UI isolate to the same result', () async {
      final big = Uint8List.fromList([for (var i = 0; i < 700 * 1024; i++) (i * 31) % 251]);
      expect(await sha256Hex(big), sha256HexSync(big));
      final text = 'é' * (600 * 1024);
      expect(await sha256Hex(text), sha256HexSync(text));
    });

    test('hashes a file in chunks off the UI isolate', () async {
      final dir = Directory.systemTemp.createTempSync('guard-hash');
      addTearDown(() => dir.deleteSync(recursive: true));
      final bytes = Uint8List.fromList([for (var i = 0; i < 300 * 1024; i++) (i * 7) % 256]);
      final file = File('${dir.path}/clip.mp4')..writeAsBytesSync(bytes);
      expect(await sha256HexOfFile(file.path), sha256HexSync(bytes));
    });

    test('hashes a lone surrogate as U+FFFD, as TextEncoder does', () {
      expect(sha256HexSync(String.fromCharCode(0xd800)), sha256HexSync([0xef, 0xbf, 0xbd]));
    });
  });

  group('event chain', () {
    const at = '2026-10-13T08:00:00.000Z';

    test('links each event to the one before', () {
      final one = appendEvent([], GuardEventType.bags, {
        'selected': ['bag-1'],
      }, at);
      final two = appendEvent(one, GuardEventType.photoAdded, {'bag': 'bag-1', 'kind': 'bag', 'sha256': 'ab' * 32}, at);

      expect((one[0].seq, one[0].prev, one[0].type), (1, genesis, 'bags'));
      expect((two[1].seq, two[1].prev), (2, one[0].hash));
      expect(two[1].data, {'bag': 'bag-1', 'kind': 'bag', 'sha256': 'ab' * 32});
      expect(
        two[1].hash,
        sha256HexSync(canonicalJson({'seq': 2, 'at': at, 'type': 'photo-added', 'data': two[1].data, 'prev': one[0].hash})),
      );
      expect(chainHead(two), two[1].hash);
      expect(chainHead([]), genesis);
      expect(verifyChain(two), (ok: true, brokenAt: null));
    });

    test('notices an edited, removed or reordered event', () {
      var events = appendEvent([], GuardEventType.bags, {
        'selected': ['bag-1'],
      }, at);
      events = appendEvent(events, GuardEventType.details, {'bag': 'bag-1', 'weightKg': 23.4}, at);
      events = appendEvent(events, GuardEventType.sealed, {'version': 1}, at);

      final edited = [
        for (final e in events) e.seq == 2 ? _withData(e, {'bag': 'bag-1', 'weightKg': 19}) : e,
      ];
      expect(verifyChain(edited), (ok: false, brokenAt: 2));

      // Rehashing the edited event doesn't help: the next one still points at the old hash.
      final rehashed = [for (final e in edited) e.seq == 2 ? _withHash(e, eventHash(e)) : e];
      expect(verifyChain(rehashed), (ok: false, brokenAt: 3));

      expect(verifyChain([events[0], events[2]]), (ok: false, brokenAt: 2));
      expect(verifyChain([events[1], events[0], events[2]]), (ok: false, brokenAt: 1));
    });

    test('stores numbers as JavaScript wrote them, and keeps nulls', () {
      final events = appendEvent([], GuardEventType.details, {
        'bag': 'bag-1',
        'weightKg': 30.0,
        'weightFrom': null,
        'photos': [
          {'n': 2.0},
        ],
      }, at);

      final data = events.single.data;
      expect(data['weightKg'], isA<int>());
      expect(((data['photos']! as List<Object?>).single! as Map<String, Object?>)['n'], isA<int>());
      expect(data.containsKey('weightFrom'), isTrue);
      expect(canonicalJson(data), '{"bag":"bag-1","photos":[{"n":2}],"weightFrom":null,"weightKg":30}');
    });

    test('a seq that is not a whole number breaks the chain', () {
      final event = appendEvent([], GuardEventType.bags, {}, at).single;
      final odd = GuardEvent(seq: 1.5, at: event.at, type: event.type, data: event.data, prev: event.prev, hash: event.hash);
      expect(verifyChain([odd]), (ok: false, brokenAt: 1));
    });
  });

  group('jsNumberString', () {
    test('writes numbers as JavaScript does', () {
      expect(jsNumberString(20), '20');
      expect(jsNumberString(20.0), '20');
      expect(jsNumberString(-0.0), '0');
      expect(jsNumberString(23.4), '23.4');
      expect(jsNumberString(1e21), '1e+21');
      expect(jsNumberString(1e20), '100000000000000000000');
      expect(jsNumberString(1e-7), '1e-7');
      expect(jsNumberString(0.000001), '0.000001');
      expect(jsNumberString(1.5e-7), '1.5e-7');
      expect(jsNumberString(9007199254740993), '9007199254740992');
      expect(jsNumberString(double.nan), 'NaN');
      expect(jsNumberString(double.negativeInfinity), '-Infinity');
    });
  });
}
