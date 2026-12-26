import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/departure_board/board_sync.dart';
import 'package:bagtrail/features/departure_board/live_activity.dart';
import 'package:bagtrail/features/departure_board/trip_reminders.dart';
import 'package:bagtrail/features/settings/delete_data.dart';
import 'package:bagtrail/features/tag_guard/reminders.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../departure_board/live_activity_test.dart' show FakeActivities;

Map<String, Object?> _tag(String luggageId) => {
  'luggageId': luggageId,
  'createdAt': '2026-10-01T00:00:00Z',
  'label': 'Black Samsonite',
  'ownerName': 'Sam',
  'phone': '+44 7700 900123',
  'email': '',
  'note': '',
};

/// A photo store whose folder can't be deleted.
class _StuckBlobStore extends BlobStore {
  _StuckBlobStore() : super.memory('item-photos');

  @override
  Future<void> deleteAll() async => throw const FileSystemException('Disk error');
}

void main() {
  late Directory cache;
  late AppStorage storage;
  late SilentReminders notifications;
  late MemoryBoardSurface surface;
  late FakeActivities activities;
  late int signingKeysDeleted;
  Object? signingKeyError;

  AppStorage memory({BlobStore? itemPhotos}) {
    final base = AppStorage.memory(
      cacheDir: cache,
      records: {
        StorageKeys.foundTags: jsonEncode({'b1': _tag('b1'), 'b2': _tag('b2')}),
        StorageKeys.tagGuard: jsonEncode({
          't1': {
            'tripId': 't1',
            'bags': <Object?>[],
            'seals': <Object?>[],
            'arrivals': <Object?>[],
            'events': <Object?>[],
            'updatedAt': '',
          },
        }),
      },
    );
    return AppStorage(
      records: base.records,
      itemPhotos: itemPhotos ?? base.itemPhotos,
      claimPhotos: base.claimPhotos,
      guardPhotos: base.guardPhotos,
      guardVideos: base.guardVideos,
      cacheDir: cache,
    );
  }

  DataDeleter deleter() => DataDeleter(
    storage: storage,
    reminders: GuardReminders(notifications, GuardSettingsStore(storage.records), TripsRepository(storage.records)),
    lock: AppLock(storage: storage, secrets: MemoryDeviceSecrets()),
    tripReminders: TripReminders(notifications),
    board: BoardWriter(surface),
    activities: FlightActivityController(activities),
    deleteSigningKey: () async {
      if (signingKeyError != null) throw signingKeyError!;
      signingKeysDeleted++;
    },
  );

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('delete-data');
    storage = memory();
    notifications = SilentReminders();
    surface = MemoryBoardSurface();
    activities = FakeActivities();
    signingKeysDeleted = 0;
    signingKeyError = null;
  });

  tearDown(() async {
    if (await cache.exists()) await cache.delete(recursive: true);
  });

  group('deleteLocalData', () {
    test('deletes the data, photos, videos and shared files but keeps the look', () async {
      final trips = TripsRepository(storage.records)
        ..saveTrips([makeTrip(id: 't1')])
        ..saveLuggages([makeLuggage(id: 'b1', tripId: 't1')]);
      storage.records
        ..set(StorageKeys.appearance, '{"scheme":"light","accent":"pink"}')
        ..set(StorageKeys.productNames, '{"6191234567890":"Harissa"}')
        ..set('unknown_key', '{}');
      final photo = Uint8List.fromList([1, 2, 3]);
      for (final store in [storage.itemPhotos, storage.claimPhotos, storage.guardPhotos, storage.guardVideos]) {
        await store.save('one', photo);
      }
      for (final folder in sharedFileFolders) {
        final dir = await Directory('${cache.path}/$folder').create();
        await File('${dir.path}/shared.json').writeAsString('{}');
      }
      final kept = await Directory('${cache.path}/other').create();

      await deleter().deleteLocalData();

      expect(trips.trips(), isEmpty);
      expect(trips.luggages(), isEmpty);
      expect(storage.records.get(StorageKeys.foundTags), isNull);
      expect(storage.records.get(StorageKeys.tagGuard), isNull);
      expect(storage.records.get(StorageKeys.appearance), '{"scheme":"light","accent":"pink"}');
      expect(storage.records.get(StorageKeys.productNames), isNull);
      expect(storage.records.get('unknown_key'), isNull);
      expect(signingKeysDeleted, 1);
      for (final store in [storage.itemPhotos, storage.claimPhotos, storage.guardPhotos, storage.guardVideos]) {
        expect(await store.load('one'), isNull, reason: store.name);
      }
      for (final folder in sharedFileFolders) {
        expect(await Directory('${cache.path}/$folder').exists(), isFalse, reason: folder);
      }
      expect(await kept.exists(), isTrue);
    });

    test('cancels the trip reminders, ends the Live Activity and clears the widgets', () async {
      TripsRepository(storage.records).saveTrips([makeTrip(id: 't1')]);
      final countdown = reminderId('t1:countdown');
      // Its payload isn't one a sync can tell, as for a countdown already on screen.
      notifications.scheduled[countdown] = PlannedReminder(id: countdown, at: DateTime(2026), title: '', body: '', route: '/');

      await deleter().deleteLocalData();

      expect(notifications.scheduled, isNot(contains(countdown)));
      expect(activities.calls, ['end']);
      expect(surface.saved, [null]);
      expect(surface.reloads, 1);
    });

    test('says so when photos could not be deleted', () async {
      storage = memory(itemPhotos: _StuckBlobStore());

      await expectLater(
        deleter().deleteLocalData(),
        throwsA(isA<DeleteDataError>().having((e) => e.message, 'message', 'Some of it could not be deleted. Try again.')),
      );
    });

    test("says so when tag guard's key could not be deleted", () async {
      signingKeyError = const FileSystemException('Keystore error');

      await expectLater(deleter().deleteLocalData(), throwsA(isA<DeleteDataError>()));
      // Everything else is gone all the same.
      expect(storage.records.get(StorageKeys.foundTags), isNull);
    });
  });
}
