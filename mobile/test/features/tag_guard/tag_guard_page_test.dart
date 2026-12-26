import 'dart:typed_data';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/photo_rules.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/features/tag_guard/tag_guard_page.dart';
import 'package:bagtrail/features/tag_guard/tidy.dart';
import 'package:bagtrail/features/tag_guard/video_store.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_camera.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

final _bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);

/// A record sealed but not signed, as when the app is closed in between: one
/// bag with a photo, a video and its tag.
JsonMap _sealed([JsonMap extra = const {}]) => guardRecordJson({
  'selected': ['bag-1'],
  'bags': [
    {
      'luggageId': 'bag-1',
      'checked': true,
      'tagNumber': '0220123456',
      'photos': [photoJson('p1')],
      'videos': [
        {'id': 'v1', 'takenAt': guardStamp, 'sha256': 'ee' * 32, 'mimeType': 'video/mp4', 'bytes': 10, 'source': 'camera'},
      ],
    },
  ],
  'seals': [
    {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32},
  ],
  'events': sealedChain(),
  'updatedAt': guardStamp,
  ...extra,
});

void main() {
  late GuardFakes fakes;

  setUp(() => fakes = GuardFakes());

  Future<ProviderContainer> open(WidgetTester tester, {JsonMap? record, double height = 852}) async {
    usePhoneSize(tester, height: height);
    final (container, _) = await pumpApp(
      tester,
      location: Routes.guard('trip-1'),
      storage: guardStorage(
        trips: [makeTrip(change: (t) => t.copyWith(flightNumber: 'TK1883'))],
        luggages: [makeLuggage(id: 'bag-1', name: 'Big suitcase')],
        record: record,
      ),
      overrides: [...fakes.overrides, FakeCamera().asOverride],
    );
    await tester.pumpAndSettle();
    return container;
  }

  group('the tag guard page', () {
    testWidgets('leads into the check-in wizard', (tester) async {
      await open(tester);

      await tapText(tester, 'Start at home');

      expect(find.text('Which bags are you checking in?'), findsOneWidget);
    });

    testWidgets('notes once that photo rules differ, and keeps the rules and terms a tap away', (tester) async {
      final container = await open(tester);

      expect(find.text(photoNote), findsOneWidget);
      await tapText(tester, 'Got it');
      expect(find.text(photoNote), findsNothing);
      expect(container.read(guardSettingsProvider).photoNoteSeen, isTrue);

      await tapText(tester, 'Photos and filming');
      expect(find.text(photoNote), findsOneWidget);
      await reveal(tester, find.text(photoTerms));
      expect(find.text(photoTerms), findsOneWidget);
      expect(photoTerms, contains("doesn't give legal advice"));
      // It never says that anything is allowed.
      expect('$photoNote $photoTerms', isNot(matches(RegExp(r'\b(legal to|allowed to|permitted)\b'))));
    });

    testWidgets('points to the CCTV request when a carousel check found a problem', (tester) async {
      await open(
        tester,
        record: _sealed({
          'arrivals': [
            {'at': guardStamp, 'outcome': 'tampered', 'luggageId': 'bag-1', 'closureState': 'broken', 'closureIntact': false},
          ],
        }),
      );

      expect(find.text('Something was wrong at the carousel'), findsOneWidget);
      await tapText(tester, 'Ask for the CCTV');
      expect(find.textContaining('CCTV'), findsWidgets);
    });

    testWidgets('signs a seal left unsigned as soon as it opens', (tester) async {
      final container = await open(tester, record: _sealed());

      final seal = container.read(guardStoreProvider).getGuardRecord('trip-1').seals.first;
      expect(find.text('Signed on your phone · key ${shortKey(seal.signature!)}'), findsOneWidget);
      expect(find.text('Not sent yet. Send it before you leave the desk.'), findsOneWidget);
    });

    testWidgets('seals carousel checks that their signed seal leaves out as soon as it opens', (tester) async {
      final container = await open(
        tester,
        record: _sealed({
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32, 'phoneSignature': phoneSignature.toJson()},
          ],
          'arrivals': [
            {'at': guardStamp, 'outcome': 'not-yours', 'scannedTag': '0220999999'},
          ],
          // Signed before the check was added.
          'arrivalSeal': {
            'sealedAt': guardStamp,
            'manifest': '{"arrivals":[]}',
            'sha256': '99' * 32,
            'phoneSignature': phoneSignature.toJson(),
          },
        }),
      );

      final record = container.read(guardStoreProvider).getGuardRecord('trip-1');
      expect(record.arrivalSeal!.sha256, isNot('99' * 32));
      expect(record.arrivalSeal!.manifest, contains('0220999999'));
      expect(record.arrivalSeal!.signature, isNotNull);
      expect(record.earlierArrivalSeals!.single.sha256, '99' * 32);
      // The check-in seal keeps the signature it had.
      expect(record.seals.single.signature!.toJson(), phoneSignature.toJson());
      final signed = find.text('Signed on your phone · key ${shortKey(phoneSignature)}');
      await reveal(tester, signed);
      expect(signed, findsOneWidget);
    });

    testWidgets('shows a seal made at home, with the way on to the desk', (tester) async {
      await open(
        tester,
        record: _sealed({
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{"stage":"home"}', 'sha256': 'cd' * 32},
          ],
        }),
      );

      expect(find.textContaining('Sealed at home'), findsOneWidget);
      expect(find.text('At the desk: add the tag numbers and weights, then seal again.'), findsOneWidget);
      await tapText(tester, 'Continue at the desk');
      expect(find.text('Seal it before you leave'), findsNothing);
      expect(find.text('Sealed'), findsOneWidget);
      expect(find.text('Next: at the desk'), findsOneWidget);
    });

    testWidgets('adds photos after the airport: the stub with a new seal, the bag to its carousel check', (tester) async {
      final container = await open(
        tester,
        height: 1400,
        record: _sealed({
          'arrivals': [
            {'at': guardStamp, 'outcome': 'match', 'luggageId': 'bag-1', 'scannedTag': '0220123456'},
          ],
          'arrivalSeal': {
            'sealedAt': guardStamp,
            'manifest': '{"type":"arrival"}',
            'sha256': '99' * 32,
            'phoneSignature': phoneSignature.toJson(),
          },
        }),
      );
      GuardRecord record() => container.read(guardStoreProvider).getGuardRecord('trip-1');

      expect(find.text('After the airport'), findsOneWidget);
      await tapText(tester, 'Claim stub');
      expect(find.text('Big suitcase · Claim stub'), findsOneWidget);
      expect(find.textContaining('Once you have left the airport'), findsOneWidget);
      await emitCapture(tester);
      await tester.pumpAndSettle();

      final afterStub = record();
      expect(afterStub.bags.single.photos.where((p) => p.kind == PhotoKind.stub), hasLength(1));
      expect(afterStub.bags.single.photos.firstWhere((p) => p.kind == PhotoKind.stub).location, isNull);
      // The desk's seal stays as it was; the stub comes with a new one, signed.
      expect([for (final seal in afterStub.seals) seal.version], [1, 2]);
      expect(afterStub.seals.first.supersededAt, isNotNull);
      expect(currentSeal(afterStub)!.signature, isNotNull);
      expect(afterStub.events.where((e) => e.type == 'unsealed').single.data, {'version': 1, 'for': 'later'});
      expect(find.textContaining('This version is not sent yet.'), findsNothing);

      await tapText(tester, 'Bag');
      await emitCapture(tester);
      await tester.pumpAndSettle();

      final afterBag = record();
      expect(afterBag.arrivals.single.laterPhotos!.single.kind, PhotoKind.bag);
      expect(afterBag.arrivalSeal!.sha256, isNot('99' * 32));
      // The seals made before are kept, signed: the first at the carousel.
      expect(afterBag.earlierArrivalSeals!.first.sha256, '99' * 32);
      expect(afterBag.earlierArrivalSeals!.last.sha256, afterStub.arrivalSeal!.sha256);
      expect(afterBag.events.last.type, 'arrival-sealed');
    });

    testWidgets('keeps the trusted contact', (tester) async {
      final container = await open(tester, record: _sealed());

      await tapText(tester, 'Trusted contact');
      await tester.enterText(fieldLabelled('Their name'), 'Sam Lee');
      await tapText(tester, 'Save contact');

      expect(find.text('Sam Lee'), findsOneWidget);
      expect(container.read(guardSettingsProvider).contact!.name, 'Sam Lee');
    });

    testWidgets('shows every seal and change, and whether the chain holds', (tester) async {
      await open(tester, record: _sealed());

      await tapText(tester, 'History');

      expect(find.text('Version 1'), findsOneWidget);
      expect(find.text('Chain intact'), findsOneWidget);
      expect(find.text('Picked bags'), findsOneWidget);
    });

    testWidgets('deletes the record with its photos and videos', (tester) async {
      final container = await open(
        tester,
        // The confirm sheet doesn't scroll, and its long message needs the height.
        height: 1000,
        record: _sealed(),
      );
      final photos = container.read(guardPhotoStoreProvider);
      final videos = container.read(guardVideoStoreProvider);
      await photos.savePhoto('p1', _bytes);
      await videos.saveVideo('v1', _bytes, 'video/mp4');

      await tester.tap(find.bySemanticsLabel('Delete record'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this record?'), findsOneWidget);
      await tapOn(tester, find.descendant(of: find.byType(BottomSheet), matching: find.text('Delete')));

      expect(find.text('Start at home'), findsOneWidget);
      expect(await photos.loadPhoto('p1'), isNull);
      expect(await videos.loadVideo('v1', 'video/mp4'), isNull);
      expect(container.read(guardStoreProvider).getGuardRecord('trip-1').seals, isEmpty);
    });

    testWidgets('sends the file through the share sheet, and asks whether it went to the contact', (tester) async {
      final container = await open(tester, record: _sealed());
      container.read(guardSettingsStoreProvider).updateGuardSettings(contact: const TrustedContact(name: 'Maria Silva'));
      await tester.pumpAndSettle();
      GuardRecord record() => container.read(guardStoreProvider).getGuardRecord('trip-1');

      await tapText(tester, 'Send it now');
      expect(fakes.sharer.shared.single.file.fileName, startsWith('Bag_record_'));
      expect(find.text('Did it go to Maria Silva?'), findsOneWidget);
      await tapText(tester, 'No, someone else');
      expect(record().seals.single.sharedAt, isNotNull);
      expect(record().seals.single.sentTo, isNull);
      expect(find.textContaining(RegExp(r'^Sent ')), findsOneWidget);

      await tapText(tester, 'Send again');
      await tapText(tester, 'Yes');
      expect(record().seals.single.sentTo, 'Maria Silva');
      expect(find.textContaining(RegExp(r'^Sent .*\. A copy went to Maria Silva$')), findsOneWidget);

      // Already said: not asked again.
      await tapText(tester, 'Send again');
      expect(find.text('Did it go to Maria Silva?'), findsNothing);
    });

    testWidgets('asks for the updated file to be sent once a carousel check follows the last one', (tester) async {
      final container = await open(tester, record: _sealed());
      const behind = 'You added to the carousel checks after sending it. Send the updated file, so whoever holds it has them too.';
      await tapText(tester, 'Send it now');
      expect(find.text(behind), findsNothing);

      container
          .read(guardStoreProvider)
          .addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      await tester.pumpAndSettle();
      expect(find.text(behind), findsOneWidget);

      await tapText(tester, 'Send the update');
      expect(find.text(behind), findsNothing);
      expect(fakes.sharer.shared.last.copy.text, contains('It includes my checks at the carousel'));
    });
  });

  group('a sealed record whose trip is gone', () {
    Future<ProviderContainer> openOrphan(WidgetTester tester) async {
      usePhoneSize(tester, height: 1000);
      final (container, _) = await pumpApp(
        tester,
        location: Routes.guard('trip-1'),
        storage: guardStorage(
          trips: const [],
          luggages: const [],
          record: _sealed({
            'seals': [
              {'version': 1, 'sealedAt': guardStamp, 'manifest': '{"trip":{"name":"Summer in Lisbon"}}', 'sha256': 'cd' * 32},
            ],
          }),
        ),
        overrides: [...fakes.overrides, FakeCamera().asOverride],
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('can still be opened, sent and deleted', (tester) async {
      final container = await openOrphan(tester);

      expect(find.text('The trip is gone'), findsOneWidget);
      expect(find.text('Summer in Lisbon'), findsOneWidget);
      expect(find.text('Trip not found.'), findsNothing);

      await tapText(tester, 'Save or send the file');
      final shared = fakes.sharer.shared.single;
      expect(shared.file.fileName, startsWith('Bag_record_Summer_in_Lisbon_'));
      expect(shared.file.folder, 'tag-guard-exports/trip-1');
      expect(container.read(guardStoreProvider).getGuardRecord('trip-1').seals.single.sharedAt, isNotNull);

      await tester.tap(find.bySemanticsLabel('Delete record'));
      await tester.pumpAndSettle();
      await tapOn(tester, find.descendant(of: find.byType(BottomSheet), matching: find.text('Delete')));
      expect(container.read(guardStoreProvider).guardRecordTripIds(), isEmpty);
      expect(find.text('Trip not found.'), findsOneWidget);
    });

    testWidgets('is listed where a screen other than the trip shows the records kept', (tester) async {
      final container = await pumpScreen(
        tester,
        const SingleChildScrollView(child: KeptGuardRecords()),
        storage: guardStorage(
          trips: const [],
          luggages: const [],
          record: _sealed({
            'seals': [
              {'version': 1, 'sealedAt': guardStamp, 'manifest': '{"trip":{"name":"Summer in Lisbon"}}', 'sha256': 'cd' * 32},
            ],
          }),
        ),
        overrides: fakes.overrides,
      );
      await tester.pumpAndSettle();

      expect([for (final record in container.read(orphanedGuardRecordsProvider)) record.tripId], ['trip-1']);
      expect(find.text('Tag guard: Summer in Lisbon'), findsOneWidget);
    });
  });
}
