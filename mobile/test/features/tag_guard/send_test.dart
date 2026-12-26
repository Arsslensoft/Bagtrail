import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/claim_pack/store.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/send.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:bagtrail/features/tag_guard/sha256.dart';
import 'package:bagtrail/features/tag_guard/share.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/features/tag_guard/video_store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
const contact = TrustedContact(name: 'Maria Silva');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory cache;
  late ProviderContainer container;
  late List<MethodCall> shares;
  late Trip trip;
  late List<Luggage> luggages;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('send');
    addTearDown(() => cache.deleteSync(recursive: true));
    shares = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, (call) async {
      shares.add(call);
      return 'com.android.mms';
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, null));

    container = ProviderContainer(
      overrides: [
        ...testOverrides(storage: AppStorage.memory(cacheDir: cache)),
        signingKeyStoreProvider.overrideWithValue(MemorySigningKeyStore()),
      ],
    );
    addTearDown(container.dispose);

    trip = makeTrip(
      name: 'Lisbon',
      change: (t) => t.copyWith(flightNumber: 'TP1234'),
    );
    luggages = [makeLuggage(id: 'bag-1', name: 'Big suitcase')];
    container.read(tripsRepositoryProvider)
      ..saveTrips([trip])
      ..saveLuggages(luggages);
    container.read(guardStoreProvider).selectBags('trip-1', ['bag-1']);
  });

  GuardSender sender() => container.read(guardSenderProvider);

  test('seals the record and signs it on the phone', () async {
    final record = await sender().sealAndSign(trip, luggages);

    expect(record.seals.single.version, 1);
    expect(record.seals.single.signature, isNotNull);
    await expectLater(sender().sealAndSign(trip, luggages), throwsA(isA<GuardRecordError>()));
  });

  test('puts the photos, videos and packed-bag photos it still has into the report', () async {
    final photo = Uint8List.fromList([0xff, 0xd8, 0x01, 0xff, 0xd9]);
    final video = Uint8List.fromList([1, 2, 3]);
    await container.read(guardPhotoStoreProvider).savePhoto('p1', photo);
    await container.read(guardVideoStoreProvider).saveVideo('v1', video, 'video/mp4');
    final claims = container.read(claimPackStoreProvider);
    await claims.photos.save('packed-1', Uint8List.fromList([0xff, 0xd8, 0x02, 0xff, 0xd9]));
    claims.addPackedPhoto('bag-1', 'packed-1');
    final store = container.read(guardStoreProvider)
      ..addBagPhoto(
        'trip-1',
        'bag-1',
        GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: testNow.toIso8601String(), sha256: sha256HexSync(photo)),
      )
      ..addBagPhoto('trip-1', 'bag-1', GuardPhoto(id: 'gone', kind: PhotoKind.tag, takenAt: testNow.toIso8601String(), sha256: 'bb' * 32))
      ..addBagVideo(
        'trip-1',
        'bag-1',
        GuardVideo(
          id: 'v1',
          takenAt: testNow.toIso8601String(),
          sha256: sha256HexSync(video),
          mimeType: 'video/mp4',
          bytes: 3,
          source: MediaSource.camera,
        ),
      );

    final packed = await sender().packedPhotos(luggages, store.getGuardRecord('trip-1'));
    expect(packed.hashes['bag-1'], hasLength(1));

    final media = await sender().recordMedia(luggages, store.getGuardRecord('trip-1'));
    expect(media[sha256HexSync(photo)], 'data:image/jpeg;base64,${base64Encode(photo)}');
    expect(media.containsKey('bb' * 32), isFalse);
    expect(media[sha256HexSync(video)], 'data:video/mp4;base64,AQID');
    expect(media[packed.hashes['bag-1']!.single], startsWith('data:image/jpeg;base64,'));

    final sealed = await sender().sealAndSign(trip, luggages);
    expect(sealed.seals.single.manifest, contains(packed.hashes['bag-1']!.single));
    final html = await sender().buildRecordReport(luggages, sealed, lang: Lang.pt);
    expect(html, contains('<img src="data:image/jpeg;base64,${base64Encode(photo)}" alt="The whole bag, closed">'));
    expect(html, contains('No photo with this fingerprint on this device'));
    expect(html, contains('<span class="tr">'));
  });

  test('leaves out of the report a photo or video whose file no longer matches its fingerprint', () async {
    final photo = Uint8List.fromList([0xff, 0xd8, 0x01, 0xff, 0xd9]);
    final video = Uint8List.fromList([1, 2, 3]);
    final store = container.read(guardStoreProvider)
      ..addBagPhoto(
        'trip-1',
        'bag-1',
        GuardPhoto(id: 'p1', kind: PhotoKind.bag, takenAt: testNow.toIso8601String(), sha256: sha256HexSync(photo)),
      )
      ..addBagVideo(
        'trip-1',
        'bag-1',
        GuardVideo(
          id: 'v1',
          takenAt: testNow.toIso8601String(),
          sha256: sha256HexSync(video),
          mimeType: 'video/mp4',
          bytes: 3,
          source: MediaSource.camera,
        ),
      );
    // Swapped on the phone after they were recorded.
    await container.read(guardPhotoStoreProvider).savePhoto('p1', Uint8List.fromList([0xff, 0xd8, 0x09, 0xff, 0xd9]));
    await container.read(guardVideoStoreProvider).saveVideo('v1', Uint8List.fromList([9, 9, 9]), 'video/mp4');

    final media = await sender().recordMedia(luggages, store.getGuardRecord('trip-1'));

    expect(media, isEmpty);
    final html = await sender().buildRecordReport(luggages, await sender().sealAndSign(trip, luggages));
    expect(html, contains('No photo with this fingerprint on this device'));
    expect(html, contains('No video with this fingerprint on this device'));
  });

  test('has nothing to report before the first seal', () async {
    expect(await sender().buildRecordReport(luggages, container.read(guardStoreProvider).getGuardRecord('trip-1')), isNull);
    await expectLater(sender().sendRecord(trip, luggages, contact, Lang.en), throwsA(isA<GuardRecordError>()));
  });

  test('hands the file to the share sheet, with a message that names the contact and the key', () async {
    final sealed = await sender().sealAndSign(trip, luggages);

    final outcome = await sender().sendRecord(trip, luggages, contact, Lang.en);

    expect(outcome.result, ShareResult.shared);
    final arguments = shares.single.arguments as Map;
    expect(arguments['title'], 'My checked baggage record');
    expect(arguments['text'], startsWith('Hi Maria, this is the record of my checked bags for Lisbon (flight TP1234).'));
    expect(arguments['text'], contains('Fingerprint: ${sealed.seals.single.sha256}'));
    expect(arguments['text'], contains("Signed with my phone's key: ${shortKey(sealed.seals.single.signature!)}"));
    // In the host's separators: on Windows the cache folder has backslashes.
    final path = p.normalize((arguments['paths'] as List).single as String);
    expect(path, endsWith(p.join('tag-guard-exports', 'trip-1', 'Bag_record_Lisbon_2026-10-15.html')));
    expect(File(path).readAsStringSync(), contains(sealed.seals.single.signature!.signature));

    expect(outcome.record.seals.single.sharedAt, isNotNull);
    expect(outcome.record.events.last.data, {'version': 1, 'via': 'share-sheet'});
  });

  test('needs no contact to send', () async {
    await sender().sealAndSign(trip, luggages);
    await sender().sendRecord(trip, luggages, null, Lang.en);
    expect((shares.single.arguments as Map)['text'], startsWith('This is the record of my checked bags for Lisbon'));
  });

  test('marks the file as sent only when the share sheet says an app took it', () async {
    await sender().sealAndSign(trip, luggages);
    for (final (answer, result) in [('', ShareResult.cancelled), ('dev.fluttercommunity.plus/share/unavailable', ShareResult.unknown)]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, (call) async => answer);

      final outcome = await sender().sendRecord(trip, luggages, null, Lang.en);

      expect(outcome.result, result);
      expect(outcome.record.seals.single.sharedAt, isNull);
    }
  });

  test('keeps the contact’s name out of the chain once the traveller says it went to them', () async {
    await sender().sealAndSign(trip, luggages);
    final sent = (await sender().sendRecord(trip, luggages, contact, Lang.en)).record;

    final noted = container.read(guardStoreProvider).noteSentTo('trip-1', 'Maria Silva');

    expect(noted.seals.single.sentTo, 'Maria Silva');
    expect(noted.events, hasLength(sent.events.length));
    expect(jsonEncode([for (final e in noted.events) e.toJson()]), isNot(contains('Maria')));
  });

  test('says the file sent is behind once a carousel check follows it, until it is sent again', () async {
    final store = container.read(guardStoreProvider);
    await sender().sealAndSign(trip, luggages);
    const check = ArrivalCheck(at: '2026-10-15T20:00:00.000Z', outcome: ArrivalOutcome.match, luggageId: 'bag-1');
    store.addArrivalCheck('trip-1', check);
    // Never sent, so nothing anyone holds is behind.
    expect(changedSinceSent(store.getGuardRecord('trip-1')), isFalse);

    await sender().sendRecord(trip, luggages, contact, Lang.en);
    expect(changedSinceSent(store.getGuardRecord('trip-1')), isFalse);

    store.addArrivalCheck('trip-1', check);
    expect(changedSinceSent(store.getGuardRecord('trip-1')), isTrue);

    // Sent before the background had sealed the check: it goes sealed and signed all the same.
    final outcome = await sender().sendRecord(trip, luggages, contact, Lang.en);
    expect(changedSinceSent(outcome.record), isFalse);
    expect(leftToSign(outcome.record), isFalse);
    expect((shares.last.arguments as Map)['text'], contains('Their fingerprint: ${outcome.record.arrivalSeal!.sha256}'));
  });

  test('sends a record whose trip is gone, named as its seal has it', () async {
    await sender().sealAndSign(trip, luggages);
    container.read(tripsRepositoryProvider).saveTrips([]);

    final outcome = await sender().sendKeptRecord('trip-1', null, Lang.en);

    expect(outcome.record.seals.single.sharedAt, isNotNull);
    expect((shares.single.arguments as Map)['text'], startsWith('This is the record of my checked bags for Lisbon (flight TP1234).'));

    // Opened to make changes that never came: it still goes, and isn't marked, as no seal is current.
    container.read(guardStoreProvider).unseal('trip-1');
    final open = await sender().sendKeptRecord('trip-1', null, Lang.en);
    expect(open.result, ShareResult.shared);
    expect(open.record.events.last.type, 'unsealed');
  });
}
