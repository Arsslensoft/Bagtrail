import 'dart:convert';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/customs/checklist.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/features/departure_board/settings.dart';
import 'package:bagtrail/features/departure_board/settings_section.dart';
import 'package:bagtrail/features/departure_board/trip_reminders.dart';
import 'package:bagtrail/features/tag_guard/reminders.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../customs/customs_harness.dart' show honey, seedTrips, wine;
import '../tag_guard/reminders_test.dart' show FakeNotifications;
import '../trips/helpers.dart' show seededStorage, useTallPhone;
import 'board_test.dart' show flight;

final now = DateTime.utc(2026, 10, 12, 6);

List<PlannedReminder> plan(
  List<Trip> trips, {
  BoardSettings settings = const BoardSettings(),
  bool pending = false,
  bool ios = true,
  bool private = false,
  DateTime? at,
  String? phone,
}) => planTripReminders(trips, at ?? now, settings: settings, customsPending: (_) => pending, ios: ios, private: private, phone: phone);

void main() {
  setUpAll(initializeDateFormatting);

  group('planTripReminders', () {
    test('plans nothing but the lock-screen nudge until the traveller turns reminders on', () {
      expect(plan([flight()]).map((r) => r.id), [reminderId('trip-1:lock-screen')]);
      expect(plan([flight()], settings: const BoardSettings(liveActivity: false)), isEmpty);
      expect(plan([makeTrip()], settings: const BoardSettings(timeToLeave: true, customsNudge: true)), isEmpty);
    });

    test('says when to leave: the travel time, then three hours at the airport, before a delayed departure', () {
      final delayed = flight().copyWith(estimatedDepartureAt: '2026-10-13T13:00:00.000Z');
      final [leave] = plan([delayed], settings: const BoardSettings(liveActivity: false, timeToLeave: true, travelMinutes: 60));

      expect(leave.at, DateTime.utc(2026, 10, 13, 9));
      expect(leave.title, 'Time to leave for the airport');
      expect(leave.body, startsWith('TU724 leaves at '));
      expect(leave.body, endsWith('Allow 60 min to get there.'));
      expect(leave.route, '/trips/trip-1');
    });

    test('nudges a day before while the customs check has things left to do, and opens it', () {
      const settings = BoardSettings(liveActivity: false, customsNudge: true);
      expect(plan([flight()], settings: settings), isEmpty);

      final [nudge] = plan([flight()], settings: settings, pending: true);
      expect((nudge.at, nudge.route), (DateTime.utc(2026, 10, 12, 12), '/trips/trip-1?open=customs'));
      expect(nudge.body, 'Some customs items for Paris still need sorting out.');
      expect(plan([flight()], settings: settings, pending: true, at: DateTime.utc(2026, 10, 12, 13)), isEmpty);
    });

    test('counts down in a notification on Android, then in flight until landing', () {
      final [countdown, inFlight] = plan([flight().copyWith(gate: 'K32')], ios: false);

      expect(countdown.at, DateTime.utc(2026, 10, 13, 6));
      expect(countdown.title, 'TU724 to CDG');
      expect(countdown.body, endsWith(' · Gate K32'));
      expect(countdown.countdown, Countdown(to: DateTime.utc(2026, 10, 13, 12), until: DateTime.utc(2026, 10, 13, 12)));
      expect(inFlight.at, DateTime.utc(2026, 10, 13, 12));
      expect(inFlight.countdown, Countdown(to: DateTime.utc(2026, 10, 13, 15, 30), until: DateTime.utc(2026, 10, 13, 15, 30)));
    });

    test("tells the times on the airports' clocks, with their zones where the phone's reads differently", () {
      Intl.defaultLocale = 'en_GB';
      addTearDown(() => Intl.defaultLocale = null);
      // Tunis is an hour ahead of UTC in October, Paris two; the phone is in Tokyo.
      final zoned = flight().copyWith(departureZone: 'Africa/Tunis', arrivalZone: 'Europe/Paris');
      const settings = BoardSettings(timeToLeave: true);

      final [leave, countdown, inFlight] = plan([zoned], settings: settings, ios: false, phone: 'Asia/Tokyo');
      expect(leave.body, 'TU724 leaves at 13:00 UTC+1. Allow 45 min to get there.');
      expect(countdown.body, 'Departs 13:00 UTC+1');
      expect(inFlight.body, 'Lands 17:30 UTC+2 in CDG');

      // In Tunis, only the arrival needs its zone.
      final [_, inTunis, landing] = plan([zoned], settings: settings, ios: false, phone: 'Africa/Tunis');
      expect((inTunis.body, landing.body), ('Departs 13:00', 'Lands 17:30 UTC+2 in CDG'));

      // A trip without zones reads on the phone's clock, as before.
      final [_, plain, _] = plan([flight()], settings: settings, ios: false, phone: 'Asia/Tokyo');
      expect(plain.body, 'Departs 21:00');
    });

    test('starts the countdown a minute from now when it is already due', () {
      final at = DateTime.utc(2026, 10, 13, 8);
      final [countdown, _] = plan([flight()], ios: false, at: at);
      expect(countdown.at, at.add(const Duration(minutes: 1)));
    });

    test('leaves the trip off the lock screen while the app lock is on', () {
      const settings = BoardSettings(timeToLeave: true, customsNudge: true);
      for (final ios in [true, false]) {
        final plans = plan([flight()], settings: settings, pending: true, ios: ios, private: true);
        expect(plans.map((r) => r.id), [reminderId('trip-1:leave'), reminderId('trip-1:customs')]);
        expect(plans.map((r) => '${r.title} ${r.body}').join(), allOf(isNot(contains('Paris')), isNot(contains('TU724'))));
      }
    });
  });

  group('TripReminders.sync', () {
    test('replaces its own reminders and leaves tag guard’s and others alone', () async {
      final notifications = FakeNotifications()
        ..pendingReminders = [
          (id: 1, payload: tripReminderPayload('/trips/old')),
          (id: 2, payload: reminderPayload('/trips/old/guard/check-in')),
          (id: 3, payload: null),
        ];
      final plans = plan([flight()]);

      await TripReminders(notifications).sync(plans);

      expect(notifications.cancelled, [1]);
      final (scheduled, payload) = notifications.scheduled.single;
      expect(scheduled, plans.single);
      expect(jsonDecode(payload), {'tripReminder': true, 'route': '/trips/trip-1'});
      expect(reminderRoute(notifications.scheduled.single.$2), '/trips/trip-1');
    });

    test('takes down a countdown on screen that no sync of this run scheduled', () async {
      final notifications = FakeNotifications();
      final ids = lockScreenReminderIds([flight()]);
      expect(ids, [reminderId('trip-1:countdown'), reminderId('trip-1:in-flight')]);

      await TripReminders(notifications).sync(plan([flight()], private: true), alsoCancel: ids);

      expect(notifications.cancelled, containsAll(ids));
    });
  });

  group('customsPendingProvider', () {
    test('schedules a customs reminder until every action is ticked, also after a re-run', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final container = ProviderContainer(
        overrides: testOverrides(
          storage: seedTrips(
            trips: [flight()],
            luggages: [
              makeLuggage(products: [wine, honey]),
            ],
          ),
        ),
      );
      addTearDown(container.dispose);
      final subscription = container.listen(customsFlowProvider('trip-1'), (_, _) {});
      addTearDown(subscription.close);
      final flow = container.read(customsFlowProvider('trip-1').notifier);
      List<int> reminders() => [
        for (final r in plan(
          [flight()],
          settings: const BoardSettings(liveActivity: false, customsNudge: true),
          pending: container.read(customsPendingProvider('trip-1')),
        ))
          r.id,
      ];

      await flow.run();
      expect(reminders(), [reminderId('trip-1:customs')]);
      final stored = container.read(cachedCustomsAnalysisProvider('trip-1'))!;
      for (final key in checklistKeys(stored.recommendations)) {
        container.read(customsChecklistStoreProvider).setCustomsChecklistItem('trip-1', key, true);
      }
      expect(reminders(), isEmpty);

      await flow.run(forceRefresh: true);
      expect(reminders(), isEmpty);

      // Something new to declare brings the reminder back.
      container.read(tripsRepositoryProvider).addProduct('bag-1', makeProduct(id: 'p-cash', barcode: 'item:cash', name: 'Cash'));
      await flow.run();
      expect(reminders(), [reminderId('trip-1:customs')]);
    });
  });

  group('settings', () {
    late FakeNotifications notifications;

    setUp(() => notifications = FakeNotifications());

    Future<ProviderContainer> pump(WidgetTester tester) async {
      useTallPhone(tester);
      final container = await pumpScreen(
        tester,
        Scaffold(body: ListView(children: const [DepartureBoardSection()])),
        storage: seededStorage(),
        overrides: [tripRemindersProvider.overrideWithValue(TripReminders(notifications)), isIOSProvider.overrideWithValue(false)],
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('turns time to leave on with a travel time, once notifications are allowed', (tester) async {
      final container = await pump(tester);
      expect(find.text('Flight on the lock screen'), findsOneWidget);
      expect(find.text('45 min'), findsNothing);

      await tester.tap(find.text('Time to leave'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 h 30'));
      await tester.pumpAndSettle();

      final settings = container.read(boardSettingsProvider);
      expect([settings.timeToLeave, settings.travelMinutes], [true, 90]);
      expect(find.textContaining('90 min to the airport'), findsOneWidget);
    });

    testWidgets('keeps a reminder off when notifications are refused', (tester) async {
      notifications.granted = false;
      final container = await pump(tester);

      await tester.tap(find.text('Customs reminder'));
      await tester.pumpAndSettle();

      expect(container.read(boardSettingsProvider).customsNudge, isNull);
      expect(find.textContaining('Allow notifications'), findsOneWidget);
      expect(container.read(recordStoreProvider).readJson(StorageKeys.departureBoardSettings), isNull);
    });
  });
}
