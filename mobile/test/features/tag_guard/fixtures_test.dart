// Tag guard against what the Capacitor app made (test/fixtures/tag_guard,
// written by the TypeScript app itself): its canonical JSON, its event
// chain and its seals. A second program that gives the same text and hashes
// shows that anyone can check a record without this app.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/seal.dart';
import 'package:bagtrail/features/tag_guard/sha256.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

JsonMap _load(String name) => jsonDecode(File('test/fixtures/tag_guard/$name').readAsStringSync()) as JsonMap;

List<JsonMap> _maps(Object? list) => [for (final item in list! as List<Object?>) item! as JsonMap];

/// [value] with its keys sorted, written by Dart's own encoder, so a number
/// saved as `20.0` instead of `20` shows.
String _sortedJson(Object? value) {
  Object? sort(Object? v) => switch (v) {
    final Map<Object?, Object?> map => {for (final key in map.keys.map((k) => '$k').toList()..sort()) key: sort(map[key])},
    final List<Object?> list => [for (final item in list) sort(item)],
    _ => v,
  };
  return jsonEncode(sort(value));
}

String _units(List<int> codes) => String.fromCharCodes(codes);

/// The values the Capacitor app hashed for `canonical.json`'s `cases`, built the same way in Dart.
final Map<String, Object?> _values = {
  'sorted': {
    'b': 1,
    'a': {
      'd': [
        3,
        {'z': 1, 'y': 2},
      ],
      'c': 2,
    },
  },
  'wholeNumbers': {
    'int': 20,
    'wholeDouble': 20.0,
    'negative': -5,
    'zero': 0,
    'negativeZero': -0.0,
    'e20': 1e20,
    'e21': 1e21,
    'maxSafe': 9007199254740991,
    'pastSafe': 9007199254740994,
    'pastSafeOdd': 9007199254740993,
    'maxValue': double.maxFinite,
    'weight': 23.0,
  },
  'fractions': {
    'a': 23.4,
    'b': 0.1 + 0.2,
    'c': 1e-7,
    'd': 1.5e-7,
    'e': 0.000001,
    'f': 1.23456e-8,
    'g': -0.5,
    'h': 5e-324,
    'i': 2.5e300,
    'j': 1 / 3,
    'k': 123456789.123,
    'l': 0.0000015,
    'lat': -26.1392,
    'lon': 28.246,
    'm': 1.5e21,
    'n': -1e-7,
  },
  'nonFinite': [double.nan, double.infinity, double.negativeInfinity],
  'strings': {
    'quote': '"',
    'backslash': r'\',
    'slash': '/',
    'controls': '\x08\x0c\n\r\t\x00\x01\x1f',
    'del': '\x7f',
    'unicode': 'Zürich → 東京 ✈ 😀',
    'separators': '  ',
    'loneHigh': _units([0xd800]),
    'loneLow': _units([0x78, 0xdc00, 0x79]),
    'reversedPair': _units([0xde00, 0xd83d]),
    'pair': _units([0xd83d, 0xde00]),
    'bom': '﻿',
    'html': '<script>&amp;</script>',
    'nel': '\u0085',
    'nbsp': ' ',
  },
  'keys': {
    'b': 1,
    'a': 2,
    'B': 3,
    '_': 4,
    'é': 5,
    'z': 6,
    '😀': 7,
    'ｚ': 8,
    '10': 9,
    '9': 10,
    '01': 11,
    '': 12,
    '4294967294': 13,
    '4294967295': 14,
    '-1': 15,
    '1.5': 16,
    '0': 17,
    ' ': 18,
    'aa': 19,
    'a\x00': 20,
  },
  'nested': [
    null,
    <Object?>[],
    <String, Object?>{},
    [<Object?>[]],
    {'a': null},
    true,
    false,
    '',
    0,
  ],
  'empty': <String, Object?>{},
  'emptyString': '',
  'event': {
    'seq': 1,
    'at': '2026-10-13T08:00:00.000Z',
    'type': 'details',
    'data': {'bag': 'bag-1', 'weightKg': 23.4, 'weightFrom': null},
    'prev': '0' * 64,
  },
};

/// The double whose IEEE 754 bits, big-endian, are [hex].
double _fromBits(String hex) {
  final data = ByteData(8)
    ..setUint32(0, int.parse(hex.substring(0, 8), radix: 16))
    ..setUint32(4, int.parse(hex.substring(8), radix: 16));
  return data.getFloat64(0);
}

void main() {
  group('canonical JSON made by the Capacitor app', () {
    final fixture = _load('canonical.json');

    test('gives identical text and hashes for tricky values', () {
      final cases = _maps(fixture['cases']);
      expect([for (final c in cases) c['name']], unorderedEquals(_values.keys));
      for (final c in cases) {
        final json = canonicalJson(_values[c['name']]);
        expect(json, c['json'], reason: '${c['name']}');
        expect(sha256HexSync(json), c['sha256'], reason: '${c['name']}');
      }
    });

    test('gives identical text for JSON as read from disk', () {
      for (final c in _maps(fixture['parsed'])) {
        final json = canonicalJson(jsonDecode(c['text']! as String));
        expect(json, c['json'], reason: '${c['text']}');
        expect(sha256HexSync(json), c['sha256']);
      }
    });

    test('writes every number as JavaScript does', () {
      final numbers = _maps(fixture['numbers']);
      expect(numbers.length, greaterThan(800));
      for (final n in numbers) {
        final value = _fromBits(n['bits']! as String);
        expect(canonicalJson(value), n['json'], reason: 'bits ${n['bits']}');
        if (value == value.truncateToDouble() && value.abs() <= 9007199254740992) {
          expect(canonicalJson(value.toInt()), n['json'], reason: 'as an int, bits ${n['bits']}');
        }
      }
    });

    test('escapes every string as JSON.stringify does, and hashes it as TextEncoder encodes it', () {
      for (final s in _maps(fixture['strings'])) {
        final text = _units([for (final unit in s['units']! as List<Object?>) unit! as int]);
        expect(canonicalJson(text), s['json'], reason: '${s['units']}');
        expect(sha256HexSync(text), s['utf8Sha256'], reason: '${s['units']}');
      }
    });

    test('orders keys as a JavaScript object does', () {
      for (final o in _maps(fixture['objects'])) {
        final map = {
          for (final entry in o['entries']! as List<Object?>)
            _units([for (final unit in (entry! as List<Object?>)[0]! as List<Object?>) unit! as int]): (entry as List<Object?>)[1],
        };
        expect(canonicalJson(map), o['json']);
      }
    });
  });

  group('a record made by the Capacitor app', () {
    final fixture = _load('record.json');
    final trip = Trip.fromJson(fixture['trip']! as JsonMap);
    final luggages = [for (final json in _maps(fixture['luggages'])) Luggage.fromJson(json)];
    final platform = fixture['platform']! as String;
    final tsRecord = fixture['record']! as JsonMap;

    test('has a chain that verifies', () {
      final record = GuardRecord.fromJson(tsRecord)!;
      expect(record.events, hasLength(28));
      expect(verifyChain(record.events), (ok: true, brokenAt: null));
      for (final event in record.events) {
        expect(eventHash(event), event.hash, reason: 'event ${event.seq}');
      }

      final store = GuardStore(RecordStore.memory({StorageKeys.tagGuard: fixture['store']! as String}));
      expect(verifyChain(store.getGuardRecord('trip-1').events), (ok: true, brokenAt: null));
    });

    test('has seals whose manifests match what Dart rebuilds from the record at sealing', () {
      final record = GuardRecord.fromJson(tsRecord)!;
      final seals = _maps(fixture['seals']);
      expect(seals, hasLength(2));
      for (final (i, seal) in seals.indexed) {
        final packed = {
          for (final MapEntry(:key, :value) in (seal['packed']! as JsonMap).entries)
            key: [for (final h in value! as List<Object?>) h! as String],
        };
        final atSealing = GuardRecord.fromJson(seal['record'])!;
        final manifest = canonicalJson(
          buildManifest(trip, luggages, atSealing, seal['sealedAt']! as String, packed: packed, platform: platform).toJson(),
        );
        // The same, but for the booking reference, which the Flutter app leaves out.
        final theirs = jsonDecode(seal['manifest']! as String) as JsonMap;
        final passenger = {...theirs['passenger']! as JsonMap}..remove('pnr');
        expect(manifest, canonicalJson({...theirs, 'passenger': passenger}), reason: 'seal ${i + 1}');
        // What they sealed still verifies.
        expect(sha256HexSync(record.seals[i].manifest), seal['sha256']);
        expect(record.seals[i].manifest, seal['manifest']);
        expect(record.seals[i].sha256, seal['sha256']);
        // Reading the manifest into its model and writing it back changes nothing else.
        expect(canonicalJson(parseManifest(record.seals[i]).toJson()), manifest);
      }
    });

    test('has an arrival seal that matches what Dart rebuilds', () {
      final arrival = fixture['arrivalSeal']! as JsonMap;
      final manifest = canonicalJson(buildArrivalManifest(GuardRecord.fromJson(arrival['record'])!, arrival['sealedAt']! as String));
      expect(manifest, arrival['manifest']);
      expect(sha256HexSync(manifest), arrival['sha256']);
      expect(GuardRecord.fromJson(tsRecord)!.arrivalSeal!.sha256, arrival['sha256']);
    });

    test('keeps every field through a read and a write', () {
      expect(_sortedJson(GuardRecord.fromJson(tsRecord)!.toJson()), _sortedJson(tsRecord));
      for (final seal in _maps(fixture['seals'])) {
        expect(_sortedJson(GuardRecord.fromJson(seal['record'])!.toJson()), _sortedJson(seal['record']));
      }

      // A change saved by the Flutter app leaves the other trips' records exactly as they were.
      final records = RecordStore.memory({StorageKeys.tagGuard: fixture['store']! as String});
      final before = jsonDecode(fixture['store']! as String) as JsonMap;
      GuardStore(records, now: () => DateTime.utc(2026, 10, 14)).logCctvRequest('trip-1', 'sms');
      final after = jsonDecode(records.get(StorageKeys.tagGuard)!) as JsonMap;
      expect(_sortedJson(after['trip-2']), _sortedJson(before['trip-2']));
      final saved = after['trip-1']! as JsonMap;
      expect(verifyChain(GuardRecord.fromJson(saved)!.events), (ok: true, brokenAt: null));
      expect(
        _sortedJson({...saved, 'events': (saved['events']! as List<Object?>).take(28).toList(), 'updatedAt': ''}),
        _sortedJson({...before['trip-1']! as JsonMap, 'updatedAt': ''}),
      );
    });

    test('is made again, hash for hash, by the same changes in the Flutter app', () async {
      var clock = DateTime.utc(2026);
      final records = RecordStore.memory({
        StorageKeys.tagGuard: jsonEncode({'trip-2': fixture['other']}),
      });
      final store = GuardStore(records, now: () => clock);
      final sealed = [
        for (final seal in _maps(fixture['seals']))
          SealDraft(sealedAt: seal['sealedAt']! as String, manifest: seal['manifest']! as String, sha256: seal['sha256']! as String),
      ];

      for (final step in _maps(fixture['steps'])) {
        clock = DateTime.parse(step['at']! as String);
        final args = step['args']! as List<Object?>;
        await _replay(
          records,
          store,
          step['op']! as String,
          args,
          trip: trip,
          luggages: luggages,
          now: clock,
          platform: platform,
          sealed: sealed,
        );
      }

      final record = store.getGuardRecord('trip-1');
      expect(verifyChain(record.events), (ok: true, brokenAt: null));
      expect(record.events.last.hash, (tsRecord['events']! as List<Object?>).cast<JsonMap>().last['hash']);
      expect(_sortedJson(record.toJson()), _sortedJson(tsRecord));
      expect(_sortedJson(jsonDecode(records.get(StorageKeys.tagGuard)!)), _sortedJson(jsonDecode(fixture['store']! as String)));
    });
  });
}

BagDetails _details(JsonMap json) {
  var details = BagDetails();
  for (final MapEntry(:key, :value) in json.entries) {
    details = details.merge(switch (key) {
      'checked' => BagDetails(checked: value),
      'tagNumber' => BagDetails(tagNumber: value),
      'tagFrom' => BagDetails(tagFrom: ValueFrom.fromJson(value)),
      'weightKg' => BagDetails(weightKg: value),
      'weightFrom' => BagDetails(weightFrom: ValueFrom.fromJson(value)),
      'marks' => BagDetails(marks: value),
      'closure' => BagDetails(closure: Closure.fromJson(value)),
      _ => throw ArgumentError('Unknown detail $key'),
    });
  }
  return details;
}

/// Runs one of the fixture's recorded store calls in the Flutter app.
Future<void> _replay(
  RecordStore records,
  GuardStore store,
  String op,
  List<Object?> args, {
  required Trip trip,
  required List<Luggage> luggages,
  required DateTime now,
  required String platform,
  required List<SealDraft> sealed,
}) async {
  const tripId = 'trip-1';
  String text(int i) => args[i]! as String;
  JsonMap map(int i) => args[i]! as JsonMap;
  switch (op) {
    case 'updateBagEvidence':
      store.updateBagEvidence(tripId, text(0), _details(map(1)));
    case 'selectBags':
      store.selectBags(tripId, [for (final id in args[0]! as List<Object?>) id! as String]);
    case 'updateDesk':
      final desk = map(0);
      if (desk.containsKey('desk') && desk.containsKey('location')) {
        store.updateDesk(tripId, desk: desk['desk'], location: GeoFix.fromJson(desk['location']));
      } else if (desk.containsKey('desk')) {
        store.updateDesk(tripId, desk: desk['desk']);
      } else {
        store.updateDesk(tripId, location: GeoFix.fromJson(desk['location']));
      }
    case 'addBagPhoto':
      store.addBagPhoto(tripId, text(0), GuardPhoto.fromJson(map(1))!);
    case 'removeBagPhoto':
      store.removeBagPhoto(tripId, text(0), text(1));
    case 'addBagVideo':
      store.addBagVideo(tripId, text(0), GuardVideo.fromJson(map(1))!);
    case 'removeBagVideo':
      store.removeBagVideo(tripId, text(0), text(1));
    case 'seal':
      final packed = {
        for (final MapEntry(:key, :value) in map(0).entries) key: [for (final h in value! as List<Object?>) h! as String],
      };
      final seal = await sealRecord(trip, luggages, store.getGuardRecord(tripId), now: now, packed: packed, platform: platform);
      // The Capacitor app sealed the booking reference too, which the Flutter app leaves out. The rest must be the
      // same; the record goes on with their seal, as a record on a phone does.
      final theirs = sealed.removeAt(0);
      final decoded = jsonDecode(theirs.manifest) as JsonMap;
      expect(
        seal.manifest,
        canonicalJson({
          ...decoded,
          'passenger': {...decoded['passenger']! as JsonMap}..remove('pnr'),
        }),
      );
      store.addSeal(tripId, theirs);
    case 'markShared':
      store.markShared(tripId, text(0), at: args.length > 1 ? text(1) : null);
    case 'unseal':
      store.unseal(tripId);
    case 'addArrivalCheck':
      store.addArrivalCheck(tripId, ArrivalCheck.fromJson(map(0))!);
    case 'sealArrivals':
      // The Capacitor app gave this seal no event of its own, so it is written straight into the record.
      final seal = await sealArrivals(store.getGuardRecord(tripId), now: now);
      final stored = records.readJson(StorageKeys.tagGuard)! as JsonMap;
      records.writeJson(StorageKeys.tagGuard, {
        ...stored,
        tripId: {...stored[tripId]! as JsonMap, 'arrivalSeal': seal.toJson(), 'updatedAt': now.toIso8601String()},
      });
    case 'logCctvRequest':
      store.logCctvRequest(tripId, text(0));
    default:
      throw ArgumentError('Unknown step $op');
  }
}
