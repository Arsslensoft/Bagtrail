import 'dart:typed_data';

import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/camera/types.dart';
import 'package:bagtrail/features/tag_guard/later.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/seal.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

final _stub = CapturedMedia(
  kind: MediaKind.photo,
  bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
  mimeType: 'image/jpeg',
  sha256: 'ab' * 32,
  takenAt: '2026-10-15T07:58:00.000Z',
  source: MediaSource.camera,
);

/// What a full phone throws when a file is written.
class _Full implements Exception {
  const _Full();
}

/// A phone whose storage refuses to keep photos.
class _FullPhotoStore extends GuardPhotoStore {
  _FullPhotoStore() : super(BlobStore.memory('tag-guard'));

  @override
  Future<void> savePhoto(String id, Uint8List bytes) async => throw const _Full();
}

/// Waits for what runs in the background, until [done].
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue, reason: 'never happened');
}

void main() {
  late GuardFakes fakes;
  late ProviderContainer container;
  late Trip trip;
  late List<Luggage> luggages;

  setUp(() => fakes = GuardFakes());

  ProviderContainer start([List<Override> overrides = const []]) {
    final container = ProviderContainer(overrides: [...testOverrides(), ...fakes.overrides, ...overrides]);
    addTearDown(container.dispose);
    trip = makeTrip();
    luggages = [makeLuggage(id: 'bag-1', name: 'Big suitcase')];
    container.read(tripsRepositoryProvider)
      ..saveTrips([trip])
      ..saveLuggages(luggages);
    // Sealed at the desk.
    container.read(guardStoreProvider)
      ..selectBags('trip-1', ['bag-1'])
      ..addSeal('trip-1', SealDraft(sealedAt: guardStamp, manifest: '{}', sha256: 'cd' * 32));
    return container;
  }

  GuardRecord record() => container.read(guardStoreProvider).getGuardRecord('trip-1');

  group('addStubPhoto', () {
    test('opens the record sealed at the desk, adds the stub and seals it again, signed', () async {
      container = start();

      final kept = await container.read(laterPhotosProvider).addStubPhoto(trip, luggages, 'bag-1', _stub);
      expect(currentSeal(kept)?.version, 2);
      expect(currentSeal(kept)!.signature, isNotNull);

      final after = record();
      expect([for (final seal in after.seals) seal.version], [1, 2]);
      expect(after.seals.first.supersededAt, isNotNull);
      expect(currentSeal(after)!.manifest, contains('"kind":"stub"'));
      expect([for (final e in after.events) e.type], ['bags', 'sealed', 'unsealed', 'photo-added', 'sealed']);
    });

    test('leaves the record sealed as it was when the photo cannot be kept', () async {
      container = start([guardPhotoStoreProvider.overrideWithValue(_FullPhotoStore())]);

      await expectLater(container.read(laterPhotosProvider).addStubPhoto(trip, luggages, 'bag-1', _stub), throwsA(isA<_Full>()));

      final after = record();
      expect(currentSeal(after)?.version, 1);
      expect([for (final e in after.events) e.type], ['bags', 'sealed']);
    });

    test('seals a record an earlier stub left open, going by the seal made at the desk', () async {
      container = start();
      container.read(guardStoreProvider).unseal('trip-1', reason: 'later');

      await container.read(laterPhotosProvider).addStubPhoto(trip, luggages, 'bag-1', _stub);

      final after = record();
      expect(currentSeal(after)?.version, 2);
      expect(after.bags.single.photos.single.kind, PhotoKind.stub);
      expect(after.events.where((e) => e.type == 'unsealed'), hasLength(1));
    });
  });

  group('addArrivalPhoto', () {
    test('keeps the photo at once, then seals and signs the checks again in the background', () async {
      container = start();
      container
          .read(guardStoreProvider)
          .addArrivalCheck('trip-1', const ArrivalCheck(at: guardStamp, outcome: ArrivalOutcome.match, luggageId: 'bag-1'));
      final atCarousel = (await container.read(guardSignerProvider).signRest('trip-1')).arrivalSeal!;

      final kept = await container.read(laterPhotosProvider).addArrivalPhoto('trip-1', 'bag-1', PhotoKind.bag, _stub);

      expect(kept.arrivals.single.laterPhotos!.single.kind, PhotoKind.bag);
      await _until(() => sealsEveryCheck(record()));
      expect(isSigned(record().arrivalSeal!), isTrue);
      // The seal made at the carousel is kept, signed.
      expect(record().earlierArrivalSeals!.single.sha256, atCarousel.sha256);
      expect(isSigned(record().earlierArrivalSeals!.single), isTrue);
    });
  });
}
