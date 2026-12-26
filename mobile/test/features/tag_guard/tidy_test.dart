import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/features/tag_guard/tidy.dart';
import 'package:bagtrail/features/tag_guard/video_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

/// Lets what started in the background finish.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

final _bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);

/// A seal, as a record stores it.
final _seal = {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32};

/// A draft never sealed, with a photo and a video, as JSON.
Map<String, Object?> _draft(String tripId) => {
  ...guardRecordJson({
    'bags': [
      {
        'luggageId': 'bag-1',
        'checked': true,
        'photos': [photoJson('p-$tripId')],
        'videos': [
          {'id': 'v-$tripId', 'takenAt': guardStamp, 'sha256': 'ee' * 32, 'mimeType': 'video/mp4', 'bytes': 4, 'source': 'camera'},
        ],
      },
    ],
  }),
  'tripId': tripId,
};

/// A sealed record with a photo and a video, as JSON.
Map<String, Object?> _record(String tripId) => {
  ...guardRecordJson({
    'seals': [_seal],
    'bags': [
      {
        'luggageId': 'bag-1',
        'checked': true,
        'photos': [photoJson('p-$tripId')],
        'videos': [
          {'id': 'v-$tripId', 'takenAt': guardStamp, 'sha256': 'ee' * 32, 'mimeType': 'video/mp4', 'bytes': 4, 'source': 'camera'},
        ],
      },
    ],
  }),
  'tripId': tripId,
};

void main() {
  late GuardFakes fakes;
  late ProviderContainer container;

  /// The app's storage holding [trips] (none written when null), sealed records for trip-1 and trip-2, and a draft
  /// for trip-3.
  Future<void> start({List<String>? trips}) async {
    fakes = GuardFakes();
    container = ProviderContainer(
      overrides: [
        ...testOverrides(
          storage: memoryStorage({
            StorageKeys.trips: ?(trips == null ? null : jsonEncode([for (final id in trips) makeTrip(id: id).toJson()])),
            StorageKeys.tagGuard: jsonEncode({'trip-1': _record('trip-1'), 'trip-2': _record('trip-2'), 'trip-3': _draft('trip-3')}),
          }),
        ),
        ...fakes.overrides,
      ],
    );
    addTearDown(container.dispose);
    for (final trip in ['trip-1', 'trip-2', 'trip-3']) {
      await container.read(guardPhotoStoreProvider).savePhoto('p-$trip', _bytes);
      await container.read(guardVideoStoreProvider).saveVideo('v-$trip', _bytes, 'video/mp4');
    }
  }

  GuardStore store() => container.read(guardStoreProvider);

  group('deleteRecord', () {
    test("deletes the trip's record, its photos and videos, and its report files", () async {
      await start(trips: ['trip-1', 'trip-2']);

      await container.read(guardCleanupProvider).deleteRecord('trip-1');

      expect(store().guardRecordTripIds(), ['trip-2', 'trip-3']);
      expect(await container.read(guardPhotoStoreProvider).loadPhoto('p-trip-1'), isNull);
      expect(await container.read(guardVideoStoreProvider).loadVideo('v-trip-1', 'video/mp4'), isNull);
      expect(await container.read(guardPhotoStoreProvider).loadPhoto('p-trip-2'), isNotNull);
      // The files it was shared as are the whole record in plain text.
      expect(fakes.sharer.deletedReports, ['trip-1']);
    });
  });

  group('deleteOrphans', () {
    test("keeps a sealed record whose trip is gone, with its photos and videos, and deletes a draft's", () async {
      await start(trips: ['trip-2']);

      await container.read(guardCleanupProvider).deleteOrphans();

      expect(store().guardRecordTripIds(), ['trip-1', 'trip-2']);
      expect(await container.read(guardPhotoStoreProvider).loadPhoto('p-trip-1'), isNotNull);
      expect(await container.read(guardVideoStoreProvider).loadVideo('v-trip-1', 'video/mp4'), isNotNull);
      expect(await container.read(guardPhotoStoreProvider).loadPhoto('p-trip-3'), isNull);
      expect(await container.read(guardVideoStoreProvider).loadVideo('v-trip-3', 'video/mp4'), isNull);
      expect([for (final record in container.read(orphanedGuardRecordsProvider)) record.tripId], ['trip-1']);
    });

    test('keeps a record with only a superseded seal, and not one with none', () {
      GuardRecord record(Map<String, Object?> extra) => GuardRecord.fromJson(guardRecordJson(extra))!;
      expect(holdsEvidence(record({})), isFalse);
      expect(
        holdsEvidence(
          record({
            'seals': [
              {..._seal, 'supersededAt': guardStamp},
            ],
          }),
        ),
        isTrue,
      );
    });

    test('deletes nothing while the trips cannot be read', () async {
      await start();
      await container.read(guardCleanupProvider).deleteOrphans();
      container.read(recordStoreProvider).set(StorageKeys.trips, 'not json');
      await container.read(guardCleanupProvider).deleteOrphans();

      expect(store().guardRecordTripIds(), ['trip-1', 'trip-2', 'trip-3']);
      expect(container.read(orphanedGuardRecordsProvider), isEmpty);
    });
  });

  group('guardTidyProvider', () {
    test('keeps a sealed record once its trip is gone, as when another phone deleted it, and deletes a draft', () async {
      await start(trips: ['trip-1', 'trip-2', 'trip-3']);
      container.read(guardTidyProvider);
      await _settle();
      expect(store().guardRecordTripIds(), ['trip-1', 'trip-2', 'trip-3']);

      container.read(tripsRepositoryProvider).saveTrips([makeTrip(id: 'trip-2')]);
      container.read(tripsProvider);
      await _settle();

      expect(store().guardRecordTripIds(), ['trip-1', 'trip-2']);
      expect(store().getGuardRecord('trip-1').seals.single.sha256, 'cd' * 32);
      expect(await container.read(guardPhotoStoreProvider).loadPhoto('p-trip-1'), isNotNull);
    });
  });
}
