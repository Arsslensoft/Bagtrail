import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/departure_board/board.dart';
import 'package:bagtrail/features/departure_board/board_sync.dart';
import 'package:bagtrail/features/departure_board/live_activity.dart';
import 'package:bagtrail/features/departure_board/lock_screen_button.dart';
import 'package:bagtrail/features/departure_board/settings.dart';
import 'package:bagtrail/features/departure_board/settings_section.dart';
import 'package:bagtrail/features/departure_board/trip_reminders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../app_lock/lock_screen_test.dart' show fast, pin;
import '../trips/helpers.dart' show seededStorage;
import 'board_test.dart' show flight;

/// Live Activities that keep what they were asked to do.
class FakeActivities implements FlightActivities {
  bool enabled = true;
  final calls = <String>[];

  @override
  Future<bool> available() async => enabled;

  @override
  Future<void> start(BoardSnapshot snapshot) async => calls.add('start ${snapshot.tripId}');

  @override
  Future<void> update(BoardSnapshot snapshot) async => calls.add('update ${snapshot.tripId}');

  @override
  Future<void> end() async => calls.add('end');
}

void main() {
  group('activityStep', () {
    final trip = flight();
    BoardSnapshot at(DateTime now, {bool private = false}) => boardSnapshot([trip], now, private: private)!;

    test('starts within six hours of departure and in flight', () {
      expect(activityStep(at(DateTime.utc(2026, 10, 13, 6)), DateTime.utc(2026, 10, 13, 6), enabled: true), ActivityStep.start);
      expect(activityStep(at(DateTime.utc(2026, 10, 13, 10)), DateTime.utc(2026, 10, 13, 10), enabled: true), ActivityStep.start);
      expect(activityStep(at(DateTime.utc(2026, 10, 13, 13)), DateTime.utc(2026, 10, 13, 13), enabled: true), ActivityStep.start);
    });

    test('only updates one started by hand before then', () {
      expect(activityStep(at(DateTime.utc(2026, 10, 13, 5, 59)), DateTime.utc(2026, 10, 13, 5, 59), enabled: true), ActivityStep.update);
      expect(activityStep(at(DateTime.utc(2026, 10, 11)), DateTime.utc(2026, 10, 11), enabled: true), ActivityStep.update);
    });

    test('ends once landed, with the lock on, with the setting off, or with no flight', () {
      final now = DateTime.utc(2026, 10, 13, 10);
      expect(activityStep(at(DateTime.utc(2026, 10, 13, 16)), DateTime.utc(2026, 10, 13, 16), enabled: true), ActivityStep.end);
      expect(activityStep(at(now, private: true), now, enabled: true), ActivityStep.end);
      expect(activityStep(at(now), now, enabled: false), ActivityStep.end);
      expect(activityStep(null, now, enabled: true), ActivityStep.end);
    });
  });

  group('sync', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    late AppStorage storage;
    late FakeActivities activities;
    late AppLock lock;

    ProviderContainer start(DateTime now) {
      final container = ProviderContainer(
        overrides: [
          appStorageProvider.overrideWithValue(storage),
          clockProvider.overrideWithValue(() => now),
          boardSurfaceProvider.overrideWithValue(MemoryBoardSurface()),
          flightActivitiesProvider.overrideWithValue(activities),
          appLockProvider.overrideWithValue(lock),
        ],
      );
      addTearDown(container.dispose);
      container.listen(flightActivitySyncProvider, (_, _) {}, fireImmediately: true);
      return container;
    }

    setUp(() {
      storage = memoryStorage();
      activities = FakeActivities();
      lock = AppLock(storage: storage, secrets: MemoryDeviceSecrets(), now: () => testNow, kdf: fast);
      TripsRepository(storage.records).saveTrips([flight()]);
    });

    test('starts the activity on the day of the flight and updates it with the gate', () async {
      final container = start(DateTime.utc(2026, 10, 13, 8));
      await pumpEventQueue();
      expect(activities.calls, ['start trip-1']);

      container.read(tripsRepositoryProvider).updateTrip('trip-1', (trip) => trip.copyWith(gate: 'K32'));
      container.read(flightActivitySyncProvider);
      await pumpEventQueue();
      expect(activities.calls, ['start trip-1', 'start trip-1']);
    });

    test('moves on to the connection once the flight before it has landed', () async {
      TripsRepository(storage.records).saveTrips([
        flight(id: 'landed', departure: '2026-10-13T02:00:00.000Z', arrival: '2026-10-13T05:00:00.000Z'),
        flight(id: 'connection', departure: '2026-10-13T10:00:00.000Z', arrival: '2026-10-13T13:00:00.000Z'),
      ]);
      start(DateTime.utc(2026, 10, 13, 6));
      await pumpEventQueue();
      expect(activities.calls, ['start connection']);
    });

    test('ends it once landed when no flight follows', () async {
      start(DateTime.utc(2026, 10, 13, 16));
      await pumpEventQueue();
      expect(activities.calls, ['end']);
    });

    test('ends it when the setting is turned off', () async {
      final container = start(DateTime.utc(2026, 10, 13, 8));
      await pumpEventQueue();

      container.read(boardSettingsStoreProvider).updateSettings(liveActivity: false);
      container.read(flightActivitySyncProvider);
      await pumpEventQueue();
      expect(activities.calls.last, 'end');
    });

    test('ends it when the app lock is turned on', () async {
      final container = start(DateTime.utc(2026, 10, 13, 8));
      await pumpEventQueue();

      await lock.enable(pin, PinKind.digits, recoverySecret: newRecoverySecret());
      container.read(flightActivitySyncProvider);
      await pumpEventQueue();
      expect(activities.calls.last, 'end');
    });
  });

  group('lock screen button and settings', () {
    late FakeActivities activities;

    setUp(() => activities = FakeActivities());

    Future<void> pump(WidgetTester tester, Widget child, {DateTime? now}) => pumpScreen(
      tester,
      Scaffold(body: ListView(children: [child])),
      storage: seededStorage(),
      now: now ?? DateTime.utc(2026, 10, 13, 2),
      overrides: [flightActivitiesProvider.overrideWithValue(activities), isIOSProvider.overrideWithValue(true)],
    ).then((_) => tester.pumpAndSettle());

    testWidgets('puts the flight on the lock screen from the trip page on the day', (tester) async {
      await pump(tester, LockScreenButton(trip: flight()));

      await tester.tap(find.text('Show on lock screen'));
      await tester.pumpAndSettle();
      expect(activities.calls, ['start trip-1']);
      expect(find.text('Your flight is on the lock screen.'), findsOneWidget);
    });

    testWidgets('offers no button days before, or where Live Activities are off', (tester) async {
      await pump(tester, LockScreenButton(trip: flight()), now: DateTime.utc(2026, 10, 10));
      expect(find.text('Show on lock screen'), findsNothing);

      activities.enabled = false;
      await pump(tester, LockScreenButton(trip: flight()));
      expect(find.text('Show on lock screen'), findsNothing);
    });

    testWidgets('turns the Live Activity off in settings', (tester) async {
      await pump(tester, const DepartureBoardSection());
      expect(find.text('Flight on the lock screen'), findsOneWidget);

      await tester.tap(find.text('Flight on the lock screen'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(DepartureBoardSection)));
      expect(container.read(boardSettingsProvider).liveActivity, false);
    });

    testWidgets('leaves the switch out where Live Activities are not available', (tester) async {
      activities.enabled = false;
      await pump(tester, const DepartureBoardSection());
      expect(find.text('Flight on the lock screen'), findsNothing);
      expect(find.textContaining('Departure board widget'), findsOneWidget);
    });
  });
}
