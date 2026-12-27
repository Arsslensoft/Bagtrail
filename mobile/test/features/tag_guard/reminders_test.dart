import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/reminders.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

final now = DateTime.utc(2026, 10, 13, 6);
final trip = makeTrip(
  name: 'Lisbon',
  change: (t) => t.copyWith(departureAt: '2026-10-13T12:00:00.000Z', arrivalAt: '2026-10-13T15:30:00.000Z'),
);

class FakeNotifications implements ReminderNotifications {
  List<PendingReminder> pendingReminders = [];
  bool granted = true;
  final cancelled = <int>[];
  final scheduled = <(PlannedReminder, String)>[];
  int pendingCalls = 0;

  @override
  Future<String?> initialize({required void Function(String route) onTap}) async => null;

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<List<PendingReminder>> pending() async {
    pendingCalls++;
    return pendingReminders;
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  Future<void> schedule(PlannedReminder reminder, {required String payload}) async => scheduled.add((reminder, payload));
}

void main() {
  late RecordStore store;
  late GuardSettingsStore settings;
  late FakeNotifications notifications;
  late GuardReminders reminders;

  setUp(() {
    store = RecordStore.memory();
    settings = GuardSettingsStore(store);
    notifications = FakeNotifications();
    final trips = TripsRepository(store)..saveTrips([trip]);
    reminders = GuardReminders(notifications, settings, trips, now: () => now);
  });

  group('planReminders', () {
    test('reminds at the desk three hours before departure and on landing', () {
      final plans = planReminders([trip], now: now);
      expect(plans, hasLength(2));
      expect(
        plans[0],
        PlannedReminder(
          id: reminderId('trip-1:desk'),
          at: DateTime.parse('2026-10-13T12:00:00.000Z').subtract(deskLead),
          title: 'At the check-in desk?',
          body: 'Record your bags for Lisbon with tag guard before they go on the belt.',
          route: '/trips/trip-1/guard/check-in',
        ),
      );
      expect(
        (plans[1].id, plans[1].at, plans[1].route),
        (reminderId('trip-1:arrival'), DateTime.parse('2026-10-13T15:30:00.000Z'), '/trips/trip-1/guard/arrival'),
      );
      expect(plans[1].title, 'Landed?');
      expect(plans[1].body, 'Scan each tag at the carousel before you take a bag off the belt (Lisbon).');
    });

    test('leaves the trip’s name off the lock screen while the app lock is on', () {
      final plans = planReminders([trip], now: now, private: true);
      expect(plans.map((plan) => plan.body), [
        'Record your bags with tag guard before they go on the belt.',
        'Scan each tag at the carousel before you take a bag off the belt.',
      ]);
      expect(plans.map((plan) => '${plan.title} ${plan.body}').join(), isNot(contains('Lisbon')));
      expect(plans.map((plan) => plan.route), planReminders([trip], now: now).map((plan) => plan.route));
    });

    test('moves the desk reminder with a delay the traveller typed in', () {
      final delayed = trip.copyWith(estimatedDepartureAt: '2026-10-13T14:00:00.000Z');
      final desk = planReminders([delayed], now: now).first;
      expect((desk.route, desk.at), ('/trips/trip-1/guard/check-in', DateTime.utc(2026, 10, 13, 11)));
    });

    test('skips what has passed and trips without times', () {
      expect(
        [
          for (final plan in planReminders([trip], now: DateTime.utc(2026, 10, 13, 10))) plan.route,
        ],
        ['/trips/trip-1/guard/arrival'],
      );
      expect(planReminders([makeTrip()], now: now), isEmpty);
    });

    test('gives each trip and reminder its own stable id', () {
      expect(reminderId('trip-1:desk'), reminderId('trip-1:desk'));
      expect(reminderId('trip-1:desk'), isNot(reminderId('trip-1:arrival')));
      expect(reminderId('trip-1:desk'), greaterThan(0));
    });

    test('gives known ids, whatever the key holds', () {
      // From the TypeScript `reminderId`.
      expect(reminderId('trip-1:desk'), 643873514);
      expect(reminderId('trip-1:arrival'), 1979287032);
      expect(reminderId('✈️ trip 😀:desk'), 353658504);
      expect(reminderId('${'a' * 50}:arrival'), 584170911);
      expect(reminderId(''), 1);
    });
  });

  group('syncReminders', () {
    test('replaces its own reminders and leaves others alone', () async {
      settings.updateGuardSettings(reminders: true);
      notifications.pendingReminders = [
        (id: 7, payload: reminderPayload('/trips/old/guard/check-in')),
        (id: 8, payload: '{}'),
        (id: 9, payload: null),
      ];

      await reminders.syncReminders([trip]);

      expect(notifications.cancelled, [7]);
      expect(notifications.scheduled, hasLength(2));
      final (desk, payload) = notifications.scheduled[0];
      expect(desk.title, 'At the check-in desk?');
      expect(jsonDecode(payload), {'tagGuard': true, 'route': '/trips/trip-1/guard/check-in'});
    });

    test('only cancels when reminders are off', () async {
      notifications.pendingReminders = [(id: 7, payload: reminderPayload('/trips/trip-1/guard/check-in'))];

      await reminders.syncReminders([trip]);

      expect(notifications.cancelled, [7]);
      expect(notifications.scheduled, isEmpty);
    });
  });

  group('enableReminders', () {
    test('turns reminders on once the phone allows them', () async {
      expect(await reminders.enableReminders(), isTrue);
      expect(settings.getGuardSettings().reminders, isTrue);
      expect(notifications.scheduled, hasLength(2));
    });

    test('stays off when refused', () async {
      notifications.granted = false;
      expect(await reminders.enableReminders(), isFalse);
      expect(settings.getGuardSettings().reminders, isNull);
    });

    test('turns them off again', () async {
      await reminders.enableReminders();
      notifications.pendingReminders = [(id: reminderId('trip-1:desk'), payload: reminderPayload('/trips/trip-1/guard/check-in'))];

      await reminders.disableReminders();

      expect(settings.getGuardSettings().reminders, isFalse);
      expect(notifications.cancelled, [reminderId('trip-1:desk')]);
    });
  });

  group('a tapped reminder', () {
    test('leads to its screen, and only to a trip screen', () {
      expect(reminderRoute(reminderPayload('/trips/trip-1/guard/arrival')), '/trips/trip-1/guard/arrival');
      expect(reminderRoute(reminderPayload('https://example.com')), isNull);
      expect(reminderRoute('not json'), isNull);
      expect(reminderRoute(null), isNull);
    });
  });

  group('the phone notifications', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    const zoneChannel = MethodChannel('flutter_timezone');
    final calls = <MethodCall>[];
    String? phoneZone;

    setUp(() {
      calls.clear();
      phoneZone = 'Europe/Lisbon';
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(zoneChannel, (call) async => phoneZone);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'initialize' => true,
          'pendingNotificationRequests' => [
            {'id': 7, 'title': 'At the check-in desk?', 'body': '', 'payload': reminderPayload('/trips/trip-1/guard/check-in')},
          ],
          'requestNotificationsPermission' => true,
          _ => null,
        };
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(zoneChannel, null);
    });

    Map<Object?, Object?> scheduleOf(PlannedReminder reminder) =>
        calls.lastWhere((call) => call.method == 'zonedSchedule').arguments as Map;

    test("schedules each reminder at its instant, in the phone's time zone, with its payload", () async {
      final phone = LocalReminderNotifications();
      final reminder = PlannedReminder(
        id: 42,
        at: DateTime.utc(2036, 10, 13, 9),
        title: 'Landed?',
        body: 'Scan each tag',
        route: '/trips/t/guard/arrival',
      );

      await phone.schedule(reminder, payload: 'p');

      expect(calls.first.method, 'initialize');
      final schedule = scheduleOf(reminder);
      expect(schedule['id'], 42);
      expect(schedule['title'], 'Landed?');
      expect(schedule['payload'], 'p');
      expect(schedule['timeZoneName'], 'Europe/Lisbon');
      // Lisbon is on summer time, an hour ahead of UTC, in October.
      expect(schedule['scheduledDateTime'], '2036-10-13T10:00:00');
      expect((schedule['platformSpecifics'] as Map)['scheduleMode'], 'inexactAllowWhileIdle');
    });

    test("falls back to UTC when the phone's zone is unknown", () async {
      phoneZone = 'Nowhere/Atlantis';
      final phone = LocalReminderNotifications();
      final reminder = PlannedReminder(
        id: 42,
        at: DateTime.utc(2036, 10, 13, 9),
        title: 'Landed?',
        body: '',
        route: '/trips/t/guard/arrival',
      );

      await phone.schedule(reminder, payload: 'p');

      expect(scheduleOf(reminder)['timeZoneName'], 'UTC');
      expect(scheduleOf(reminder)['scheduledDateTime'], '2036-10-13T09:00:00');
    });

    test('lists what is pending, and asks for permission', () async {
      final phone = LocalReminderNotifications();

      expect(await phone.pending(), [(id: 7, payload: reminderPayload('/trips/trip-1/guard/check-in'))]);
      expect(await phone.requestPermission(), isTrue);
      await phone.cancel(7);
      expect(calls.where((call) => call.method == 'initialize'), hasLength(1));
      expect(calls.last.method, 'cancel');
    });

    test("has an icon that is the app's own, and that release builds keep", () {
      const res = 'android/app/src/main/res';

      expect(File('$res/${reminderIcon.substring(1)}.xml').existsSync(), isTrue);
      expect(File('$res/raw/keep.xml').readAsStringSync(), contains('tools:keep="$reminderIcon"'));
    });
  });
}
