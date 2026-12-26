import 'dart:convert';

import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/report.dart';
import 'package:bagtrail/features/tag_guard/seal.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

const stampAt = '2026-10-13T07:58:00.000Z';
final known = 'ab' * 32;
final lost = 'cd' * 32;
final video = 'ef' * 32;
const dataUrl = 'data:image/jpeg;base64,/9j/AAAA';
const fix = GeoFix(lat: -26.1392, lon: 28.246, accuracyM: 25, at: stampAt);

final record = GuardRecord(
  tripId: 'trip-1',
  desk: const DeskInfo(desk: '42', location: fix),
  updatedAt: stampAt,
  bags: [
    BagEvidence(
      luggageId: 'bag-1',
      checked: true,
      tagNumber: '0220123456',
      tagFrom: ValueFrom.scan,
      weightKg: 23.4,
      weightFrom: ValueFrom.photo,
      marks: 'Yellow ribbon',
      closure: const Closure(kind: ClosureKind.zipTie, number: 'A123'),
      photos: [
        GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: stampAt, sha256: known, source: MediaSource.camera, location: fix),
        GuardPhoto(
          id: 'p2',
          kind: PhotoKind.scale,
          takenAt: stampAt,
          sha256: lost,
          source: MediaSource.file,
          originalSha256: '11' * 32,
          exifTakenAt: '2026-10-13T09:57:00+02:00',
        ),
      ],
      videos: [
        GuardVideo(
          id: 'v1',
          takenAt: stampAt,
          sha256: video,
          mimeType: 'video/mp4',
          bytes: 1000,
          durationS: 12.3,
          source: MediaSource.camera,
        ),
      ],
    ),
  ],
);

/// A phone's key, and a signature by it.
SealSignature signedWith(int key) =>
    SealSignature(signature: base64Encode(List.filled(64, key)), publicKey: publicKeyPem(List.filled(32, key)));

Future<Seal> sealFor({
  String name = 'Big suitcase',
  GuardRecord? source,
  int version = 1,
  SealSignature? signature,
  String? boardingPass,
}) async {
  final draft = await sealRecord(
    makeTrip(
      change: (trip) => trip.copyWith(flightNumber: 'TK1883', fromAirportCode: 'JNB', toAirportCode: 'FRA'),
    ),
    [
      makeLuggage(
        id: 'bag-1',
        name: name,
        products: [
          makeProduct(
            name: 'Nutella',
            quantity: 2,
            change: (product) => product.copyWith(brand: 'Ferrero'),
          ),
        ],
        change: (luggage) => boardingPass == null ? luggage : luggage.copyWith(boardingPass: boardingPass),
      ),
    ],
    source ?? record,
    now: DateTime.utc(2026, 10, 13, 8, 12),
    platform: 'ios',
  );
  return Seal(version: version, sealedAt: draft.sealedAt, manifest: draft.manifest, sha256: draft.sha256, signature: signature);
}

void main() {
  group('buildReportHtml', () {
    test('lays out each checked bag with its tag, weight, seal, photos, video and contents', () async {
      final seal = await sealFor();
      final html = buildReportHtml(seal: seal, media: {known: dataUrl, video: 'data:video/mp4;base64,AAAA'});

      expect(html, contains('sealed at 2026-10-13 08:12 UTC'));
      expect(html, contains('Fingerprint (SHA-256): ${seal.sha256}'));
      expect(html, contains('JNB → FRA'));
      expect(html, contains('<h2>Big suitcase</h2>'));
      expect(html, contains('<td>0 220 123456 (scanned from the claim stub)</td>'));
      expect(html, contains('<td>Turkish Airlines (TK)</td>'));
      expect(html, contains('<td>23.4 kg (read from the photo)</td>'));
      expect(html, contains('<td>Yellow ribbon</td>'));
      expect(html, contains('<td>Numbered zip tie no. A123</td>'));
      expect(html, contains('<img src="$dataUrl" alt="The whole bag, closed">'));
      expect(html, contains('Taken with the app’s camera'));
      expect(
        html,
        contains(
          'Picked from the phone’s files; the camera says it was taken 2026-10-13T09:57:00+02:00; original file <code>${'11' * 32}</code>',
        ),
      );
      expect(html, contains('No photo with this fingerprint on this device'));
      expect(html, contains(lost));
      expect(html, contains('<video controls playsinline preload="metadata" src="data:video/mp4;base64,AAAA"></video>'));
      expect(html, contains('Video, 12.3 s'));
      expect(html, contains('<td>Nutella (Ferrero)</td>'));
      expect(html, contains('<td>42</td>'));
      expect(html, contains('https://www.openstreetmap.org/?mlat=-26.1392&amp;mlon=28.246'));
    });

    test('names the passenger, and holds no booking reference, not even in the sealed text', () async {
      final seal = await sealFor(
        boardingPass: buildBoardingPass(name: 'DOE/JANE', pnr: 'XYZ789', from: 'JNB', to: 'FRA', carrier: 'TK', flight: '1883'),
      );
      final html = buildReportHtml(seal: seal, media: {});

      expect(html, contains('<td>DOE/JANE</td>'));
      expect(html, contains('<td>TK1883 · JNB → FRA · '));
      expect(html, isNot(contains('Booking reference')));
      expect(html, isNot(contains('XYZ789')));
      expect(seal.manifest, isNot(contains('XYZ789')));
    });

    test('says when a bag had no claim stub yet', () async {
      final untagged = record.copyWith(bags: [record.bags[0].copyWith(tagNumber: null, tagFrom: null)]);
      final html = buildReportHtml(
        seal: await sealFor(name: 'Bag', source: untagged),
        media: {},
      );
      expect(html, contains('Not recorded: the claim stub had not been handed over'));
    });

    test('writes a signature and a key as text, never as markup', () async {
      const odd = SealSignature(signature: '</pre><script>alert(1)</script>', publicKey: '<img src=x onerror=alert(2)>');
      final html = buildReportHtml(
        seal: await sealFor(signature: odd),
        media: {},
        arrivalSeal: const ArrivalSeal(sealedAt: stampAt, manifest: '{}', sha256: 'a1', signature: odd),
        earlierArrivalSeals: const [ArrivalSeal(sealedAt: stampAt, manifest: '{}', sha256: 'a0', signature: odd)],
      );

      expect(html, isNot(contains('<script>')));
      expect(html, isNot(contains('<img src=x')));
      expect('&lt;/pre&gt;&lt;script&gt;alert(1)&lt;/script&gt;'.allMatches(html), hasLength(3));
      // The three seals have one key, and its file shows once.
      expect('&lt;img src=x onerror=alert(2)&gt;'.allMatches(html), hasLength(1));
    });

    test('shows the phone’s signature, its key, and how to check them with openssl', () async {
      final signature = signedWith(7);
      final seal = await sealFor(signature: signature);
      final html = buildReportHtml(seal: seal, media: {});

      expect(html, contains('<strong>Signature</strong>'));
      expect(html, contains('Signed on the passenger’s phone. Key fingerprint: ${shortKey(signature)}'));
      expect(html, contains('<h3>signature.b64</h3>\n<pre>${signature.signature}</pre>'));
      expect(html, contains('<h3>key.pem</h3>\n<pre>${signature.publicKey.trim()}</pre>'));
      expect(html, contains('openssl pkeyutl -verify -pubin -inkey key.pem -rawin -in record.sha256 -sigfile signature.bin'));
      expect(html, contains('must give <code>${keyFingerprint(signature.publicKey)}</code>'));
      expect(html, contains('OpenSSL 3.0 or later'));
    });

    test('says in every language that the time is the phone’s, and what the signature leaves open', () async {
      final seal = await sealFor(signature: signedWith(7));
      final en = reportStrings(Lang.en);
      for (final lang in Lang.values) {
        final html = buildReportHtml(seal: seal, media: {}, lang: lang);
        final strings = reportStrings(lang);
        for (final text in [en.phoneTime, en.signatureShows, strings.phoneTime, strings.signatureShows]) {
          expect(html, contains(text), reason: lang.name);
        }
      }
      final html = buildReportHtml(seal: seal, media: {});
      expect(html, contains('They are what the phone said: no outside authority confirmed them.'));
      expect(html, contains('has not changed since the phone with this key signed it, not when that was.'));
    });

    test('says plainly when a seal is not signed', () async {
      final html = buildReportHtml(seal: await sealFor(), media: {});
      expect(html, contains('<p>Not signed.</p>'));
      expect(html, contains(reportStrings(Lang.en).phoneTime));
      expect(html, isNot(contains(reportStrings(Lang.en).signatureShows)));
      expect(html, isNot(contains('openssl pkeyutl')));
    });

    test('gives each sealed text its own files, and each key once', () async {
      final (first, second) = (signedWith(7), signedWith(8));
      final home = Seal(version: 1, sealedAt: stampAt, manifest: '{}', sha256: '77' * 32, supersededAt: stampAt, signature: first);
      final seal = await sealFor(version: 2, signature: first);
      final html = buildReportHtml(
        seal: seal,
        history: [home, seal],
        media: {},
        // The app was installed again before landing, so the checks have another key.
        arrivalSeal: ArrivalSeal(sealedAt: stampAt, manifest: '{"type":"arrival"}', sha256: '99' * 32, signature: second),
      );

      expect('<h3>key.pem</h3>'.allMatches(html), hasLength(1));
      expect(html, contains('<h3>key-2.pem</h3>\n<pre>${second.publicKey.trim()}</pre>'));
      expect(
        html,
        contains(
          '<td>Version 1</td><td><code>record-v1.b64</code>, <code>signature-v1.b64</code>, <code>key.pem</code></td><td><code>${'77' * 32}</code></td>',
        ),
      );
      expect(html, contains('<code>arrival.b64</code>, <code>arrival-signature.b64</code>, <code>key-2.pem</code>'));
      expect(html, contains('signed on the passenger’s phone, key ${shortKey(first)}'));
    });

    test('carries the exact sealed text, Base64-encoded', () async {
      final seal = await sealFor();
      final block = RegExp(r'<h3>record\.b64</h3>\n<pre>([A-Za-z0-9+/=]+)</pre>').firstMatch(buildReportHtml(seal: seal, media: {}))![1]!;

      expect(utf8.decode(base64Decode(block)), seal.manifest);
    });

    test('escapes what the traveller typed', () async {
      final html = buildReportHtml(
        seal: await sealFor(name: '<img src=x onerror=alert(1)>'),
        media: {},
      );

      expect(html, isNot(contains('<img src=x')));
      expect(html, contains('&lt;img src=x onerror=alert(1)&gt;'));
    });

    test('lists carousel checks with the weight change, the seal state and their own seal', () async {
      final html = buildReportHtml(
        seal: await sealFor(),
        media: {},
        arrivals: const [
          ArrivalCheck(
            at: '2026-10-13T18:40:00.000Z',
            outcome: ArrivalOutcome.tampered,
            luggageId: 'bag-1',
            weightKg: 26.1,
            closureIntact: false,
            closureState: ClosureState.broken,
          ),
          ArrivalCheck(at: '2026-10-13T18:41:00.000Z', outcome: ArrivalOutcome.notYours, scannedTag: '0220999999'),
          ArrivalCheck(
            at: '2026-10-13T18:43:00.000Z',
            outcome: ArrivalOutcome.tampered,
            luggageId: 'bag-1',
            scannedTag: '0220123456',
            tagFrom: ValueFrom.typed,
            closureIntact: true,
            closureState: ClosureState.intact,
            closureNumberMatches: false,
          ),
          ArrivalCheck(
            at: '2026-10-13T18:44:00.000Z',
            outcome: ArrivalOutcome.tampered,
            luggageId: 'bag-1',
            closureIntact: false,
            closureState: ClosureState.missing,
          ),
        ],
        arrivalSeal: ArrivalSeal(
          sealedAt: '2026-10-13T18:42:00.000Z',
          manifest: '{"type":"arrival"}',
          sha256: '99' * 32,
          signature: signedWith(7),
        ),
      );

      expect(
        html,
        contains(
          'Their bag, but with its seal broken, missing or changed, or a different weight · Big suitcase · weighed 26.1 kg (+2.7 kg since check-in) · '
          'seal on the zips broken',
        ),
      );
      expect(html, contains('tag 0 220 123456 (typed) · seal on the zips unbroken, but with another number than the one recorded at home'));
      expect(html, contains('Big suitcase · seal on the zips missing'));
      expect(html, contains('can show who handled this bag. Ask them to keep it.'));
      expect(html, contains('Scanned a tag that is not theirs · tag 0 220 999999'));
      expect(html, contains('Fingerprint (SHA-256): ${'99' * 32}'));
      expect(html, contains('<h3>Carousel checks: arrival.b64</h3>'));
    });

    test('shows photos taken after the airport and keeps the carousel seal they replaced', () async {
      final html = buildReportHtml(
        seal: await sealFor(),
        media: {'ee' * 32: 'data:image/jpeg;base64,AA=='},
        arrivals: [
          ArrivalCheck(
            at: '2026-10-13T18:40:00.000Z',
            outcome: ArrivalOutcome.match,
            luggageId: 'bag-1',
            laterPhotos: [GuardPhoto(id: 'l1', kind: PhotoKind.bag, takenAt: '2026-10-13T19:30:00.000Z', sha256: 'ee' * 32)],
          ),
        ],
        arrivalSeal: ArrivalSeal(sealedAt: '2026-10-13T19:31:00.000Z', manifest: '{"type":"arrival","v":2}', sha256: '98' * 32),
        earlierArrivalSeals: [
          ArrivalSeal(sealedAt: '2026-10-13T18:41:00.000Z', manifest: '{"type":"arrival"}', sha256: '99' * 32, signature: signedWith(7)),
        ],
      );

      expect(html, contains('alt="After the airport: the whole bag, closed"'));
      expect(html, contains('<h3>Earlier seals of the carousel checks</h3>'));
      expect(html, contains('signed on the passenger’s phone, key ${shortKey(signedWith(7))} · ${'99' * 32}'));
      expect(html, contains('<h3>Earlier carousel checks: arrival-1.b64</h3>'));
      expect(html, contains('<h3>arrival-1-signature.b64</h3>'));
      expect(html, contains('<h3>Carousel checks: arrival.b64</h3>'));
    });

    test('says plainly that a bag recorded at home has no photos from the airport, and needs none', () async {
      final homeOnly = record.copyWith(
        bags: [
          record.bags.first.copyWith(photos: [record.bags.first.photos.first]),
        ],
      );
      final seal = await sealFor(source: homeOnly, version: 2);
      final home = Seal(version: 1, sealedAt: stampAt, manifest: '{"stage":"home"}', sha256: '77' * 32, supersededAt: stampAt);
      final html = buildReportHtml(seal: seal, history: [home, seal], media: {}, lang: Lang.de);

      expect(html, contains(reportStrings(Lang.en).noAirportPhotos));
      expect(html, contains(reportStrings(Lang.de).noAirportPhotos));
      expect(html, contains('Version 1, at home'));

      // With a photo at the desk, or from before the seal at home, it says nothing.
      expect(buildReportHtml(seal: await sealFor(version: 2), history: [home], media: {}), isNot(contains('No photos were taken')));
      expect(buildReportHtml(seal: seal, media: {}), isNot(contains('No photos were taken')));
    });

    test('shows earlier seals and the change log with its chain', () async {
      final seal = await sealFor(version: 2);
      final history = [
        Seal(version: 1, sealedAt: stampAt, manifest: '{}', sha256: '77' * 32, supersededAt: '2026-10-13T08:05:00.000Z'),
        seal,
      ];
      final events = appendEvent(appendEvent([], GuardEventType.sealed, {'version': 1}, stampAt), GuardEventType.unsealed, {
        'version': 1,
      }, stampAt);

      final html = buildReportHtml(seal: history[1], history: history, events: events, media: {});

      expect(
        html,
        contains(
          '<tr><th>Version 1</th><td>sealed 2026-10-13 07:58 UTC by the phone’s clock, replaced 2026-10-13 08:05 UTC · not signed · ${'77' * 32}</td></tr>',
        ),
      );
      expect(html, contains('The chain is intact.'));
      expect(html, contains('<td>Unsealed to make changes</td>'));

      final broken = [
        for (final e in events)
          e.seq == 1 ? GuardEvent(seq: e.seq, at: e.at, type: e.type, data: const {'version': 9}, prev: e.prev, hash: e.hash) : e,
      ];
      expect(buildReportHtml(seal: history[1], history: history, events: broken, media: {}), contains('The chain is broken at entry 1.'));
    });

    test('says which clock each time is from', () async {
      final html = buildReportHtml(
        seal: await sealFor(signature: signedWith(7)),
        media: {},
      );

      expect(html, contains('sealed at 2026-10-13 08:12 UTC, by the clock on their phone'));
      expect(html, contains('Times in this record are from the passenger’s phone, whose clock its owner can set'));
      expect(html, isNot(contains('at check-in and sealed')));
    });

    test("carries each earlier seal's own text and signature, to check on its own", () async {
      final signature = signedWith(7);
      final first = await sealFor(signature: signature);
      final earlier = Seal(
        version: 1,
        sealedAt: first.sealedAt,
        manifest: first.manifest,
        sha256: first.sha256,
        signature: signature,
        supersededAt: '2026-10-13T08:20:00.000Z',
      );
      final current = await sealFor(version: 2, name: 'Bigger suitcase');

      final html = buildReportHtml(seal: current, history: [earlier, current], media: {});

      expect(html, contains('signed on the passenger’s phone, key ${shortKey(signature)} · ${first.sha256}'));
      expect(html, contains('<h3>Version 1: record-v1.b64</h3>\n<pre>${base64Encode(utf8.encode(first.manifest))}</pre>'));
      expect(html, contains('<h3>signature-v1.b64</h3>\n<pre>${signature.signature}</pre>'));
      expect(html, isNot(contains('record-v2.b64')));
    });

    test('checks the change log against the one the seal fingerprinted', () async {
      final events = appendEvent(
        appendEvent([], GuardEventType.bags, {
          'selected': ['bag-1'],
        }, stampAt),
        GuardEventType.desk,
        {'desk': '42'},
        stampAt,
      );
      final seal = await sealFor(source: record.copyWith(events: events));
      final later = appendEvent(appendEvent(events, GuardEventType.sealed, {'version': 1}, stampAt), GuardEventType.shared, {
        'via': 'sms',
      }, stampAt);

      expect(
        buildReportHtml(seal: seal, events: later, media: {}),
        contains('The first 2 entries are the ones version 1 sealed: the hash of entry 2 is the one its fingerprinted text holds.'),
      );

      // A log rewritten since: its own links hold, but it no longer starts with what was sealed.
      final rewritten = appendEvent(
        appendEvent([], GuardEventType.bags, {
          'selected': ['bag-9'],
        }, stampAt),
        GuardEventType.desk,
        {'desk': '42'},
        stampAt,
      );
      final html = buildReportHtml(seal: seal, events: rewritten, media: {});
      expect(html, contains('The chain is intact.'));
      expect(html, contains('<strong>The log does not start with the entries version 1 sealed'));

      // Shorter than what was sealed.
      expect(
        buildReportHtml(seal: seal, events: events.sublist(0, 1), media: {}),
        contains('<strong>The log does not start with the entries'),
      );
    });

    test('escapes the fingerprints and codes a stored record holds, like any other value', () async {
      const bad = '"><script>alert(1)</script>';
      final manifest = canonicalJson({
        'app': 'lo-tag-guard',
        'v': 2,
        'sealedAt': stampAt,
        'trip': {'name': 'Trip'},
        'previous': {'version': 1, 'sha256': bad},
        'bags': [
          {
            'id': 'bag-1',
            'name': 'Bag',
            'tagNumber': '',
            'photos': [
              {'kind': 'bag', 'takenAt': stampAt, 'sha256': bad, 'source': 'file', 'originalSha256': bad},
            ],
            'videos': [
              {'takenAt': stampAt, 'sha256': bad, 'mimeType': 'video/mp4', 'bytes': 1, 'source': 'camera'},
            ],
            'contents': <Object?>[],
          },
        ],
      });
      final html = buildReportHtml(
        seal: Seal(version: 2, sealedAt: stampAt, manifest: manifest, sha256: bad),
        history: [Seal(version: 1, sealedAt: stampAt, manifest: '{}', sha256: bad.replaceFirst('1', '2'))],
        media: {bad: 'data:image/jpeg;base64,AA"onerror="x'},
        arrivals: const [ArrivalCheck(at: stampAt, outcome: ArrivalOutcome.match)],
        arrivalSeal: const ArrivalSeal(sealedAt: stampAt, manifest: '{}', sha256: bad),
        events: [GuardEvent(seq: 1, at: stampAt, type: 'bags', data: const {}, prev: genesis, hash: bad)],
      );

      expect(html, isNot(contains('<script>')));
      expect(html, isNot(contains('"onerror="')));
      expect(html, contains('&quot;&gt;&lt;script&gt;'));
    });

    test('says when carousel checks came after their seal and are not covered by it yet', () async {
      final html = buildReportHtml(
        seal: await sealFor(),
        media: {},
        arrivals: const [ArrivalCheck(at: stampAt, outcome: ArrivalOutcome.match)],
        arrivalSeal: const ArrivalSeal(sealedAt: stampAt, manifest: '{}', sha256: 'a1'),
        arrivalsSealed: false,
      );
      expect(html, contains('came after the seal below, which does not cover them yet.'));
      expect(
        buildReportHtml(
          seal: await sealFor(),
          media: {},
          arrivals: const [ArrivalCheck(at: stampAt, outcome: ArrivalOutcome.match)],
        ),
        contains('They are not sealed yet.'),
      );
    });

    test('adds the translation of the labels and notice for the destination', () async {
      final html = buildReportHtml(seal: await sealFor(), media: {}, lang: Lang.pt);
      expect(html, contains('Checked baggage record <span class="tr">·'));
      expect(html, matches(RegExp(r'<p class="tr">[^<]+</p>')));
      final arabic = buildReportHtml(seal: await sealFor(), media: {}, lang: Lang.ar);
      expect(arabic, contains('<span class="tr" dir="rtl">'));
    });
  });
}
