import 'dart:convert';

import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/seal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

const _stamp = '2026-10-13T07:58:00.000Z';
final _sealedAt = DateTime.utc(2026, 10, 13, 8, 12);
final _photoHash = 'ab' * 32;

final _trip = makeTrip(
  change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'jnb', toAirportCode: 'fra', departureAt: '2026-10-13T10:00:00.000Z'),
);
final _suitcase = makeLuggage(
  id: 'bag-1',
  name: 'Big suitcase',
  products: [
    makeProduct(
      name: 'Nutella',
      quantity: 2,
      change: (p) => p.copyWith(brand: 'Ferrero'),
    ),
  ],
  change: (l) => l.copyWith(
    boardingPass: buildBoardingPass(name: 'DOE/JANE', pnr: 'XYZ789', from: 'JNB', to: 'FRA', carrier: 'TK', flight: '1883'),
  ),
);
final _backpack = makeLuggage(id: 'bag-2', name: 'Backpack');

final _record = GuardRecord(
  tripId: 'trip-1',
  updatedAt: _stamp,
  bags: [
    BagEvidence(
      luggageId: 'bag-1',
      tagNumber: '0220123456',
      weightKg: 23.4,
      marks: '  Yellow ribbon on the handle ',
      photos: [GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: _stamp, sha256: _photoHash)],
    ),
    const BagEvidence(luggageId: 'bag-2'),
  ],
);

Map<String, Object?> _decode(String json) => jsonDecode(json) as Map<String, Object?>;

void main() {
  group('canonicalJson', () {
    test('sorts keys at every level and keeps array order', () {
      expect(
        canonicalJson({
          'b': 1,
          'a': {
            'd': [
              3,
              {'z': 1, 'y': 2},
            ],
            'c': 2,
          },
        }),
        '{"a":{"c":2,"d":[3,{"y":2,"z":1}]},"b":1}',
      );
    });

    test('leaves out fields that are not set', () {
      // Dart has no undefined: the models leave unset fields out of their JSON, and null stays null.
      final photo = GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: _stamp, sha256: 'x');
      expect(canonicalJson(photo.toJson()), '{"id":"p1","kind":"bag","sha256":"x","takenAt":"$_stamp"}');
      expect(canonicalJson({'b': null, 'c': 'x'}), '{"b":null,"c":"x"}');
    });
  });

  group('sha256Hex', () {
    test('matches the FIPS 180-2 test vector', () async {
      expect(await sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    test('hashes bytes the same as the text they encode', () async {
      expect(await sha256Hex(utf8.encode('abc')), await sha256Hex('abc'));
    });
  });

  group('sealRecord', () {
    test('fingerprints the exact text it keeps', () async {
      final seal = await sealRecord(_trip, [_suitcase, _backpack], _record, now: _sealedAt);

      expect(seal.sealedAt, '2026-10-13T08:12:00.000Z');
      expect(await sha256Hex(seal.manifest), seal.sha256);
      final asSeal = Seal(version: 1, sealedAt: seal.sealedAt, manifest: seal.manifest, sha256: seal.sha256);
      expect(canonicalJson(parseManifest(asSeal).toJson()), seal.manifest);
      expect(canonicalJson(jsonDecode(seal.manifest)), seal.manifest);
    });

    test('covers the checked bags with their tag, weight, photos and contents', () async {
      final seal = await sealRecord(_trip, [_suitcase, _backpack], _record, now: _sealedAt);
      final manifest = _decode(seal.manifest);

      expect(manifest['trip'], {
        'name': 'Summer in Lisbon',
        'flightNumber': 'TK1883',
        'from': 'JNB',
        'to': 'FRA',
        'departureAt': '2026-10-13T10:00:00.000Z',
      });
      expect(manifest['passenger'], containsPair('name', 'DOE/JANE'));
      expect(manifest['passenger'], containsPair('flight', 'TK1883'));
      // The booking reference and the surname are enough to change or cancel the booking.
      expect(manifest['passenger'], isNot(contains('pnr')));
      expect(seal.manifest, isNot(contains('XYZ789')));
      expect(manifest['passenger'], allOf(containsPair('from', 'JNB'), containsPair('to', 'FRA')));
      // The backpack has no tag: a cabin bag, so not in the record.
      expect(manifest['bags'], [
        {
          'id': 'bag-1',
          'name': 'Big suitcase',
          'tagNumber': '0220123456',
          'weightKg': 23.4,
          'marks': 'Yellow ribbon on the handle',
          'photos': [
            {'kind': 'bag', 'takenAt': _stamp, 'sha256': _photoHash},
          ],
          'contents': [
            {'name': 'Nutella', 'brand': 'Ferrero', 'barcode': '3017620422003', 'quantity': 2},
          ],
        },
      ]);
    });

    test('gives a different fingerprint when anything recorded changes', () async {
      final original = await sealRecord(_trip, [_suitcase], _record, now: _sealedAt);
      final heavier = await sealRecord(
        _trip,
        [_suitcase],
        _record.copyWith(bags: [_record.bags[0].copyWith(weightKg: 31.0)]),
        now: _sealedAt,
      );
      final morePacked = await sealRecord(
        _trip,
        [
          _suitcase.copyWith(
            products: [
              ..._suitcase.products,
              makeProduct(id: 'x', name: 'Socks', barcode: '1'),
            ],
          ),
        ],
        _record,
        now: _sealedAt,
      );

      expect(heavier.sha256, isNot(original.sha256));
      expect(morePacked.sha256, isNot(original.sha256));
    });
  });

  group('shortFingerprint', () {
    test('groups the first 16 characters in fours', () {
      expect(shortFingerprint('3f2a9c1d77e012ab${'0' * 48}'), '3f2a 9c1d 77e0 12ab');
    });
  });

  group('version 2 manifests', () {
    const at = '2026-10-13T07:50:00.000Z';
    const fix = GeoFix(lat: -26.1392, lon: 28.246, accuracyM: 25, at: at);

    test('covers the desk, the event chain, seals, videos and packed photos, and seals a bag with no stub yet', () async {
      final withEvents = appendEvent(
        appendEvent([], GuardEventType.bags, {
          'selected': ['bag-2'],
        }, at),
        GuardEventType.desk,
        {'desk': '42'},
        at,
      );
      final v2 = _record.copyWith(
        desk: const DeskInfo(desk: ' 42 ', location: fix),
        events: withEvents,
        seals: [Seal(version: 1, sealedAt: at, manifest: '{}', sha256: 'cd' * 32, supersededAt: at)],
        bags: [
          BagEvidence(
            luggageId: 'bag-2',
            checked: true,
            weightKg: 9.8,
            weightFrom: ValueFrom.photo,
            closure: const Closure(kind: ClosureKind.zipTie, number: 'A123'),
            photos: [
              GuardPhoto(
                id: 'p9',
                kind: PhotoKind.bag,
                takenAt: at,
                sha256: _photoHash,
                source: MediaSource.file,
                originalSha256: 'ee' * 32,
                exifTakenAt: '2026-10-13T09:49:00+02:00',
                location: fix,
              ),
            ],
            videos: [
              GuardVideo(
                id: 'v1',
                takenAt: at,
                sha256: 'aa' * 32,
                mimeType: 'video/mp4',
                bytes: 1234,
                durationS: 12.3,
                source: MediaSource.camera,
              ),
            ],
          ),
        ],
      );

      final seal = await sealRecord(
        _trip,
        [_suitcase, _backpack],
        v2,
        now: _sealedAt,
        packed: {
          'bag-2': ['ff' * 32],
        },
      );
      final manifest = _decode(seal.manifest);

      expect(manifest['v'], 2);
      expect(manifest['version'], 2);
      expect(manifest['previous'], {'version': 1, 'sha256': 'cd' * 32});
      expect(manifest['desk'], {'desk': '42', 'location': fix.toJson()});
      expect(manifest['device'], {'platform': devicePlatform()});
      expect(manifest['log'], {'count': 2, 'head': chainHead(withEvents)});
      expect(manifest['bags'], [
        {
          'id': 'bag-2',
          'name': 'Backpack',
          'tagNumber': '',
          'weightKg': 9.8,
          'weightFrom': 'photo',
          'closure': {'kind': 'zip-tie', 'number': 'A123'},
          'photos': [
            {
              'kind': 'bag',
              'takenAt': at,
              'sha256': _photoHash,
              'source': 'file',
              'originalSha256': 'ee' * 32,
              'exifTakenAt': '2026-10-13T09:49:00+02:00',
              'location': fix.toJson(),
            },
          ],
          'videos': [
            {'takenAt': at, 'sha256': 'aa' * 32, 'mimeType': 'video/mp4', 'bytes': 1234, 'durationS': 12.3, 'source': 'camera'},
          ],
          'packedPhotos': [
            {'sha256': 'ff' * 32},
          ],
          'contents': <Object?>[],
        },
      ]);
    });

    test('seals the carousel checks against the check-in seal and the chain', () async {
      final events = appendEvent([], GuardEventType.arrival, {'outcome': 'match'}, at);
      final sealed = _record.copyWith(
        events: events,
        seals: [Seal(version: 1, sealedAt: at, manifest: '{}', sha256: 'cd' * 32)],
        arrivals: [
          ArrivalCheck(
            at: at,
            outcome: ArrivalOutcome.match,
            luggageId: 'bag-1',
            weightKg: 23.1,
            closureIntact: true,
            closureState: ClosureState.intact,
            photos: [GuardPhoto(id: 'a1', kind: PhotoKind.closure, takenAt: at, sha256: _photoHash)],
          ),
        ],
      );

      final arrival = await sealArrivals(sealed, now: _sealedAt);

      expect(await sha256Hex(arrival.manifest), arrival.sha256);
      expect(jsonDecode(arrival.manifest), {
        'app': 'lo-tag-guard',
        'type': 'arrival',
        'v': 2,
        'sealedAt': '2026-10-13T08:12:00.000Z',
        'seal': {'version': 1, 'sha256': 'cd' * 32},
        'log': {'count': 1, 'head': chainHead(events)},
        'arrivals': [
          {
            'at': at,
            'outcome': 'match',
            'luggageId': 'bag-1',
            'weightKg': 23.1,
            'closureIntact': true,
            'closureState': 'intact',
            'photos': [
              {'kind': 'closure', 'takenAt': at, 'sha256': _photoHash},
            ],
          },
        ],
      });
    });
  });

  group('devicePlatform', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('names the platform for manifests', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(devicePlatform(), 'ios');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(devicePlatform(), 'android');
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(devicePlatform(), 'web');
    });
  });
}
