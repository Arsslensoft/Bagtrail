/// Tag guard's reminders at the airport: one at the check-in desk before
/// each departure, one at the carousel on landing.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../utils/trip_time.dart';
import '../app_lock/app_lock.dart';
import 'settings.dart';

/// How long before departure the desk reminder fires: about when people reach the check-in desk.
const deskLead = Duration(hours: 3);

/// The reminders' icon on Android, a drawable of the app (`res/drawable`), kept in release builds by `res/raw/keep.xml`.
const reminderIcon = '@drawable/ic_reminder';

class PlannedReminder {
  const PlannedReminder({required this.id, required this.at, required this.title, required this.body, required this.route, this.countdown});

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// Where tapping it leads.
  final String route;

  /// Shown as an ongoing notification counting down, on Android, instead of an alert.
  final Countdown? countdown;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.id == id &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.route == route &&
      other.countdown == countdown;

  @override
  int get hashCode => Object.hash(id, at, title, body, route, countdown);

  @override
  String toString() => 'PlannedReminder($id, ${isoString(at)}, $title, $route)';
}

/// An ongoing notification's countdown: to [to], gone at [until].
class Countdown {
  const Countdown({required this.to, required this.until});

  final DateTime to;
  final DateTime until;

  @override
  bool operator ==(Object other) => other is Countdown && other.to == to && other.until == until;

  @override
  int get hashCode => Object.hash(to, until);
}

/// A stable 31-bit id per trip and reminder, so rescheduling replaces
/// rather than duplicates.
int reminderId(String key) {
  var hash = 0;
  for (final rune in key.runes) {
    // JavaScript's `charCodeAt(0)` of each code point: its first UTF-16 unit.
    final unit = rune > 0xffff ? 0xd800 + ((rune - 0x10000) >> 10) : rune;
    hash = (hash * 31 + unit).toSigned(32);
  }
  final id = hash.abs() % 2000000000;
  return id == 0 ? 1 : id;
}

/// The reminders still ahead: one at the desk before each departure, delay
/// and all, one at the carousel on landing. [private], while the app lock is on, leaves the
/// trip's name off the lock screen.
List<PlannedReminder> planReminders(List<Trip> trips, {DateTime? now, bool private = false}) {
  final at = now ?? DateTime.now();
  return [for (final trip in trips) ..._planTrip(trip, at, private: private)];
}

List<PlannedReminder> _planTrip(Trip trip, DateTime now, {required bool private}) {
  final departure = effectiveDeparture(trip);
  final arrival = parseIso(trip.arrivalAt);
  return [
    if (departure != null && departure.subtract(deskLead).isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:desk'),
        at: departure.subtract(deskLead),
        title: 'At the check-in desk?',
        body: private
            ? 'Record your bags with tag guard before they go on the belt.'
            : 'Record your bags for ${trip.name} with tag guard before they go on the belt.',
        route: Routes.checkIn(trip.id),
      ),
    if (arrival != null && arrival.isAfter(now) && (departure == null || arrival.isAfter(departure)))
      PlannedReminder(
        id: reminderId('${trip.id}:arrival'),
        at: arrival,
        title: 'Landed?',
        body: private
            ? 'Scan each tag at the carousel before you take a bag off the belt.'
            : 'Scan each tag at the carousel before you take a bag off the belt (${trip.name}).',
        route: Routes.arrival(trip.id),
      ),
  ];
}

/// What tag guard puts in each reminder, so it can tell its own apart and knows where a tap leads.
String reminderPayload(String route) => jsonEncode({'tagGuard': true, 'route': route});

bool _isOurs(String? payload) => _decode(payload)?['tagGuard'] == true;

JsonMap? _decode(String? payload) {
  if (payload == null || payload.isEmpty) return null;
  try {
    return asMap(jsonDecode(payload));
  } on FormatException {
    return null;
  }
}

/// Where a tapped reminder leads, or null when it isn't one of tag guard's.
String? reminderRoute(String? payload) {
  final route = asString(_decode(payload)?['route']);
  return route != null && route.startsWith('/trips/') ? route : null;
}

/// A reminder the phone holds.
typedef PendingReminder = ({int id, String? payload});

/// The phone's notifications. Tests replace it.
abstract interface class ReminderNotifications {
  /// Sets notifications up, once, at start, and calls [onTap] with the route of each tapped reminder.
  /// Returns the route of the reminder that opened the app, if one did.
  Future<String?> initialize({required void Function(String route) onTap});

  /// Asks to show notifications. False when refused.
  Future<bool> requestPermission();

  Future<List<PendingReminder>> pending();

  Future<void> cancel(int id);

  Future<void> schedule(PlannedReminder reminder, {required String payload});
}

/// Notifications through flutter_local_notifications.
///
/// Reminders are scheduled in the phone's time zone, by the name the phone
/// itself gives it, so its own clock reads it. They fire at their instant
/// whatever zone the phone moves to later.
class LocalReminderNotifications implements ReminderNotifications {
  LocalReminderNotifications([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initialized;
  void Function(String route)? _onTap;
  tz.Location _zone = tz.UTC;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'tag-guard',
      'Tag guard reminders',
      channelDescription: 'At the check-in desk before you fly, and at the carousel when you land.',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  /// The flight's countdown on Android: an ongoing notification on its own
  /// quiet channel, with a chronometer counting down to [Countdown.to]
  /// without updates, gone at [Countdown.until]. iOS shows a plain alert;
  /// its countdown is the Live Activity.
  static NotificationDetails _countdownDetails(Countdown countdown, {required DateTime from}) => NotificationDetails(
    android: AndroidNotificationDetails(
      'flight-countdown',
      'Flight countdown',
      channelDescription: 'Counts down to your flight from 6 hours before, until you land.',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      usesChronometer: true,
      chronometerCountDown: true,
      when: countdown.to.millisecondsSinceEpoch,
      timeoutAfter: countdown.until.difference(from).inMilliseconds,
      category: AndroidNotificationCategory.status,
      // It names the flight and when it leaves: on a locked phone, Android
      // shows only that the app has a notification.
      visibility: NotificationVisibility.private,
    ),
    iOS: const DarwinNotificationDetails(),
  );

  Future<void> _ensureInitialized() => _initialized ??= _setUp();

  Future<void> _setUp() async {
    _zone = await _phoneZone();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(reminderIcon),
        // Permission is asked for when the traveller turns reminders on, not at start.
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
      onDidReceiveNotificationResponse: (response) {
        final route = reminderRoute(response.payload);
        if (route != null) _onTap?.call(route);
      },
    );
  }

  /// The phone's time zone, or UTC when it can't be told.
  static Future<tz.Location> _phoneZone() async => zoneNamed(await readPhoneZone()) ?? zoneNamed('UTC') ?? tz.UTC;

  @override
  Future<String?> initialize({required void Function(String route) onTap}) async {
    _onTap = onTap;
    await _ensureInitialized();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp == true ? reminderRoute(launch?.notificationResponse?.payload) : null;
  }

  @override
  Future<bool> requestPermission() async {
    await _ensureInitialized();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, badge: false, sound: true) ?? false;
    return false;
  }

  @override
  Future<List<PendingReminder>> pending() async {
    await _ensureInitialized();
    return [for (final request in await _plugin.pendingNotificationRequests()) (id: request.id, payload: request.payload)];
  }

  @override
  Future<void> cancel(int id) async {
    await _ensureInitialized();
    await _plugin.cancel(id: id);
  }

  @override
  Future<void> schedule(PlannedReminder reminder, {required String payload}) async {
    await _ensureInitialized();
    await _plugin.zonedSchedule(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      scheduledDate: tz.TZDateTime.from(reminder.at, _zone),
      notificationDetails: switch (reminder.countdown) {
        final countdown? => _countdownDetails(countdown, from: reminder.at),
        null => _details,
      },
      // Exact alarms need a permission the app doesn't ask for; a few minutes either way is fine at an airport.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }
}

/// Turns tag guard's reminders on and off, and keeps them in step with the trips.
class GuardReminders {
  GuardReminders(this._notifications, this._settings, this._trips, {this.now = DateTime.now, this.private = _never});

  final ReminderNotifications _notifications;
  final GuardSettingsStore _settings;
  final TripsRepository _trips;

  /// The clock, which tests fix.
  final DateTime Function() now;

  /// Whether the app lock is on, so reminders leave the trip's name out.
  final bool Function() private;

  static bool _never() => false;

  /// Syncs run one after another, so two never cancel and schedule at once.
  Future<void> _queue = Future.value();

  /// Replaces tag guard's scheduled reminders with the ones [trips] need now.
  /// Other notifications stay. Never throws.
  Future<void> syncReminders(List<Trip> trips) => _queue = _queue.then((_) => _sync(trips));

  Future<void> _sync(List<Trip> trips) async {
    try {
      final ours = [
        for (final reminder in await _notifications.pending())
          if (_isOurs(reminder.payload)) reminder.id,
      ];
      for (final id in ours) {
        await _notifications.cancel(id);
      }
      if (_settings.getGuardSettings().reminders != true) return;
      for (final plan in planReminders(trips, now: now(), private: private())) {
        try {
          await _notifications.schedule(plan, payload: reminderPayload(plan.route));
        } on Object catch (err) {
          // Due a moment ago, say: the others still go in.
          debugPrint('Could not schedule ${plan.route}: $err');
        }
      }
    } on Object catch (err) {
      debugPrint('Could not update the tag guard reminders: $err');
    }
  }

  /// Asks for permission and turns reminders on. False when the phone refused.
  Future<bool> enableReminders() async {
    final bool granted;
    try {
      granted = await _notifications.requestPermission();
    } on Object catch (err) {
      debugPrint('Could not ask to show reminders: $err');
      return false;
    }
    if (!granted) return false;
    _settings.updateGuardSettings(reminders: true);
    await syncReminders(_trips.trips());
    return true;
  }

  Future<void> disableReminders() async {
    _settings.updateGuardSettings(reminders: false);
    await syncReminders(_trips.trips());
  }
}

/// The phone's notifications: one instance for the app, set up in `main`.
final reminderNotificationsProvider = Provider<ReminderNotifications>((ref) => LocalReminderNotifications());

final guardRemindersProvider = Provider<GuardReminders>(
  (ref) => GuardReminders(
    ref.watch(reminderNotificationsProvider),
    ref.watch(guardSettingsStoreProvider),
    ref.watch(tripsRepositoryProvider),
    now: ref.watch(clockProvider),
    private: () => ref.read(appLockProvider).enabled,
  ),
);

/// Keeps the reminders in step with the trips (`useGuardReminders`): watch
/// it once, at the root of the app. It syncs now and after every change to
/// the trips, and when the app lock is turned on or off.
final guardReminderSyncProvider = Provider<void>((ref) {
  final trips = ref.watch(tripsProvider);
  final lock = ref.watch(appLockProvider);
  final private = lock.enabled;
  void changed() {
    if (lock.enabled != private) ref.invalidateSelf();
  }

  lock.addListener(changed);
  ref.onDispose(() => lock.removeListener(changed));
  unawaited(ref.read(guardRemindersProvider).syncReminders(trips));
});
