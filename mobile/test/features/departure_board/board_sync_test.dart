import 'dart:convert';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/departure_board/board_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../app_lock/lock_screen_test.dart' show fast, pin;
import 'board_test.dart' show flight;

class _FailingSurface extends MemoryBoardSurface {
  bool fail = true;

  @override
  Future<void> save(String? json) async {
    if (fail) throw StateError('no app group');
    await super.save(json);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStorage storage;
  late MemoryBoardSurface surface;
  late AppLock lock;
  late ProviderContainer container;

  ProviderContainer start({MemoryBoardSurface? using}) {
    surface = using ?? MemoryBoardSurface();
    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(storage),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 13, 6)),
        boardSurfaceProvider.overrideWithValue(surface),
        appLockProvider.overrideWithValue(lock),
      ],
    );
    addTearDown(container.dispose);
    container.listen(departureBoardSyncProvider, (_, _) {}, fireImmediately: true);
    return container;
  }

  Map<String, Object?>? last() => surface.saved.last == null ? null : jsonDecode(surface.saved.last!) as Map<String, Object?>;

  setUp(() {
    storage = memoryStorage();
    lock = AppLock(storage: storage, secrets: MemoryDeviceSecrets(), now: () => testNow, kdf: fast);
  });

  test('writes the board at start and reloads the widgets', () async {
    TripsRepository(storage.records).saveTrips([flight()]);
    container = start();
    await pumpEventQueue();

    expect(surface.saved, hasLength(1));
    expect(last()?['tripId'], 'trip-1');
    expect(surface.reloads, 1);
  });

  test('clears the board when no flight is ahead', () async {
    container = start();
    await pumpEventQueue();

    expect(surface.saved, [null]);
  });

  test('follows a gate typed in, and skips writes that change nothing', () async {
    TripsRepository(storage.records).saveTrips([flight()]);
    container = start();
    await pumpEventQueue();
    final trips = container.read(tripsRepositoryProvider);

    trips.updateTrip('trip-1', (trip) => trip.copyWith(gate: 'K32'));
    container.read(departureBoardSyncProvider);
    await pumpEventQueue();
    expect(last()?['gate'], 'K32');

    trips.updateTrip('trip-1', (trip) => trip.copyWith(description: 'Not on the board'));
    container.read(departureBoardSyncProvider);
    await pumpEventQueue();
    expect(surface.saved, hasLength(2));
    expect(surface.reloads, 2);
  });

  test('follows the bags packed', () async {
    final trips = TripsRepository(storage.records)..saveTrips([flight()]);
    final bag = trips.createLuggage(tripId: 'trip-1', name: 'Carry-on', color: '#7C3AED');
    container = start();
    await pumpEventQueue();
    expect([last()?['bags'], last()?['bagsPacked']], [1, 0]);

    container.read(tripsRepositoryProvider).addProduct(bag.id, makeProduct());
    container.read(departureBoardSyncProvider);
    await pumpEventQueue();
    expect([last()?['bags'], last()?['bagsPacked']], [1, 1]);
  });

  test('writes a private board once the app lock is turned on', () async {
    TripsRepository(storage.records).saveTrips([flight().copyWith(gate: 'K32')]);
    container = start();
    await pumpEventQueue();
    expect(last()?['private'], false);

    await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());
    container.read(departureBoardSyncProvider);
    await pumpEventQueue();

    expect(last()?['private'], true);
    expect(surface.saved.last, isNot(contains('K32')));
    expect(surface.saved.last, isNot(contains('Paris')));
  });

  test('tries again after a failed write', () async {
    TripsRepository(storage.records).saveTrips([flight()]);
    final failing = _FailingSurface();
    container = start(using: failing);
    await pumpEventQueue();
    expect(failing.saved, isEmpty);

    failing.fail = false;
    await container.read(boardWriterProvider).write(null);
    expect(failing.saved, [null]);
  });
}
