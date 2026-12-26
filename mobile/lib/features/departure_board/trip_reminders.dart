/// Reminders around a flight, beside tag guard's: when to leave for the
/// airport, the customs check a day before, the nudge to put the flight on
/// the lock screen on iOS, and the countdown notification on Android.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../utils/trip_time.dart';
import '../app_lock/app_lock.dart';
import '../customs/checklist.dart';
import '../customs/customs_flow.dart';
import '../tag_guard/reminders.dart';
import 'board_sync.dart';
import 'live_activity.dart';
import 'settings.dart';

/// How long before departure the customs reminder fires.
const customsLead = Duration(hours: 24);

/// The leads a time-to-leave reminder adds up: the travel time the
/// traveller set, then [deskLead] at the airport.
DateTime leaveAt(DateTime departure, BoardSettings settings) => departure.subtract(deskLead).subtract(settings.travelTime);

/// The reminders still ahead for [trips] at [now]. [customsPending] tells
/// whether a trip's customs check has things left to do. [ios] picks the
/// lock-screen nudge (iOS) or the countdown notification (Android).
/// [private], while the app lock is on, leaves the trip's name out and puts
/// nothing on the lock screen. Times read on the airports' clocks, with
/// their zone when the phone's ([phone]) reads differently, so that they
/// still read right once the phone has moved on to another zone.
List<PlannedReminder> planTripReminders(
  List<Trip> trips,
  DateTime now, {
  required BoardSettings settings,
  required bool Function(String tripId) customsPending,
  required bool ios,
  bool private = false,
  String? phone,
}) => [
  for (final trip in trips)
    ..._planTrip(trip, now, settings: settings, customsPending: customsPending, ios: ios, private: private, phone: phone),
];

List<PlannedReminder> _planTrip(
  Trip trip,
  DateTime now, {
  required BoardSettings settings,
  required bool Function(String tripId) customsPending,
  required bool ios,
  required bool private,
  required String? phone,
}) {
  final departure = effectiveDeparture(trip);
  if (departure == null) return const [];
  final arrival = parseIso(trip.arrivalAt);
  final clock = formatFlightClock(isoString(departure), zone: trip.departureZone, phone: phone);
  final flight = trip.flightNumber?.trim();
  final named = flight == null || flight.isEmpty ? trip.name : flight;
  final leave = leaveAt(departure, settings);
  final lockScreen = departure.subtract(liveActivityLead);
  // A countdown already due starts a minute from now, as one can't be scheduled in the past.
  DateTime soonest(DateTime at) => at.isAfter(now) ? at : now.add(const Duration(minutes: 1));
  final gate = [
    if (trip.terminal case final terminal? when terminal.isNotEmpty) 'Terminal $terminal',
    if (trip.gate case final gate? when gate.isNotEmpty) 'Gate $gate',
  ];

  return [
    if (settings.timeToLeaveOn && leave.isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:leave'),
        at: leave,
        title: 'Time to leave for the airport',
        body: private
            ? 'Your flight leaves at $clock. Allow ${settings.travelTime.inMinutes} min to get there.'
            : '$named leaves at $clock. Allow ${settings.travelTime.inMinutes} min to get there.',
        route: Routes.trip(trip.id),
      ),
    if (settings.customsNudgeOn && customsPending(trip.id) && departure.subtract(customsLead).isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:customs'),
        at: departure.subtract(customsLead),
        title: 'Customs check before you fly',
        body: private
            ? 'Some customs items still need sorting out before your flight.'
            : 'Some customs items for ${trip.name} still need sorting out.',
        route: Routes.customs(trip.id),
      ),
    if (settings.liveActivityOn && !private && ios && lockScreen.isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:lock-screen'),
        at: lockScreen,
        title: 'Flying today',
        body: 'Tap to put your flight on the lock screen.',
        route: Routes.trip(trip.id),
      ),
    if (settings.liveActivityOn && !private && !ios && departure.isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:countdown'),
        at: soonest(lockScreen),
        title: [named, if (trip.toAirportCode case final to? when to.isNotEmpty) 'to ${to.toUpperCase()}'].join(' '),
        body: ['Departs $clock', ...gate].join(' · '),
        route: Routes.trip(trip.id),
        countdown: Countdown(to: departure, until: departure),
      ),
    if (settings.liveActivityOn && !private && !ios && arrival != null && arrival.isAfter(departure) && arrival.isAfter(now))
      PlannedReminder(
        id: reminderId('${trip.id}:in-flight'),
        at: soonest(departure),
        title: 'In flight',
        body: [
          'Lands ${formatFlightClock(isoString(arrival), zone: trip.arrivalZone, phone: phone)}',
          if (trip.toAirportCode case final to? when to.isNotEmpty) 'in ${to.toUpperCase()}',
        ].join(' '),
        route: Routes.trip(trip.id),
        countdown: Countdown(to: arrival, until: arrival),
      ),
  ];
}

/// The ids of [trips]' reminders that show on the lock screen: the
/// countdown and in-flight notifications, which stay on screen through a
/// restart of the app, when the last sync's ids are forgotten. Taken down
/// when the app lock is turned on, since they name the flight.
List<int> lockScreenReminderIds(Iterable<Trip> trips) => [
  for (final trip in trips)
    for (final kind in ['countdown', 'in-flight']) reminderId('${trip.id}:$kind'),
];

/// Every id a trip's reminders can have.
List<int> tripReminderIds(String tripId) => [
  for (final kind in ['leave', 'customs', 'lock-screen', 'countdown', 'in-flight']) reminderId('$tripId:$kind'),
];

/// What these reminders put in each notification, so their sync tells its own apart from tag guard's.
String tripReminderPayload(String route) => jsonEncode({'tripReminder': true, 'route': route});

bool _isOurs(String? payload) {
  if (payload == null || payload.isEmpty) return false;
  try {
    return asMap(jsonDecode(payload))?['tripReminder'] == true;
  } on FormatException {
    return false;
  }
}

/// Keeps the trip reminders in step. Other notifications stay.
class TripReminders {
  TripReminders(this._notifications);

  final ReminderNotifications _notifications;

  /// Syncs run one after another, so two never cancel and schedule at once.
  Future<void> _queue = Future.value();

  /// What the last sync scheduled. A countdown already on screen is no
  /// longer pending, so the next sync cancels it by its id.
  Set<int> _scheduled = {};

  /// Replaces the scheduled trip reminders with [plans], and takes down
  /// [alsoCancel], which may be on screen. Never throws.
  Future<void> sync(List<PlannedReminder> plans, {Iterable<int> alsoCancel = const []}) => _queue = _queue.then((_) async {
    try {
      final ours = {
        ..._scheduled,
        ...alsoCancel,
        for (final reminder in await _notifications.pending())
          if (_isOurs(reminder.payload)) reminder.id,
      };
      for (final id in ours) {
        await _notifications.cancel(id);
      }
      _scheduled = {};
      for (final plan in plans) {
        try {
          await _notifications.schedule(plan, payload: tripReminderPayload(plan.route));
          _scheduled.add(plan.id);
        } on Object catch (err) {
          debugPrint('Could not schedule ${plan.route}: $err');
        }
      }
    } on Object catch (err) {
      debugPrint('Could not update the trip reminders: $err');
    }
  });

  /// Cancels every one for [trips], those on screen too, for deleting the data.
  Future<void> cancelAll(List<Trip> trips) => sync(const [], alsoCancel: [for (final trip in trips) ...tripReminderIds(trip.id)]);

  /// Asks to show notifications, before a reminder is turned on. False when refused.
  Future<bool> requestPermission() async {
    try {
      return await _notifications.requestPermission();
    } on Object catch (err) {
      debugPrint('Could not ask to show reminders: $err');
      return false;
    }
  }
}

final tripRemindersProvider = Provider<TripReminders>((ref) => TripReminders(ref.watch(reminderNotificationsProvider)));

/// Whether the phone is an iPhone, for the lock-screen nudge. Tests override it.
final isIOSProvider = Provider<bool>((ref) => defaultTargetPlatform == TargetPlatform.iOS);

/// Whether the trip's customs check has things left to do: recommendations
/// not ticked off, or, for a trip with bags and a destination, a check
/// never run.
final customsPendingProvider = Provider.family<bool, String>((ref, tripId) {
  final trip = ref.watch(tripProvider(tripId));
  if (trip == null || ref.watch(tripLuggagesProvider(tripId)).isEmpty) return false;
  final analysis = ref.watch(cachedCustomsAnalysisProvider(tripId));
  if (analysis == null) return trip.toAirportCode?.isNotEmpty ?? false;
  final ticked = ref.watch(customsChecklistProvider(tripId));
  return checklistKeys(analysis.recommendations).any((key) => ticked[key] != true);
});

/// Keeps the trip reminders in step: watch it once, at the root of the app.
/// It syncs now, after every change to the trips, their customs checks and
/// the settings, when the app lock is turned on or off, when the app comes
/// back to the foreground, and when the phone is in another time zone.
final tripReminderSyncProvider = Provider<void>((ref) {
  final trips = ref.watch(tripsProvider);
  final settings = ref.watch(boardSettingsProvider);
  final lock = ref.watch(appLockProvider);
  final phone = ref.watch(phoneZoneProvider);
  final private = lock.enabled;
  final pending = {
    if (settings.customsNudgeOn)
      for (final trip in trips) trip.id: ref.watch(customsPendingProvider(trip.id)),
  };
  void changed() {
    if (lock.enabled != private) ref.invalidateSelf();
  }

  lock.addListener(changed);
  final resumed = OnResume(ref.invalidateSelf);
  WidgetsBinding.instance.addObserver(resumed);
  ref.onDispose(() {
    lock.removeListener(changed);
    WidgetsBinding.instance.removeObserver(resumed);
  });
  final plans = planTripReminders(
    trips,
    ref.read(clockProvider)(),
    settings: settings,
    customsPending: (id) => pending[id] ?? false,
    ios: ref.read(isIOSProvider),
    private: private,
    phone: phone,
  );
  // A countdown on screen from before a restart is in no list of ours, so
  // while the lock is on every trip's is taken down by its id.
  unawaited(ref.read(tripRemindersProvider).sync(plans, alsoCancel: private ? lockScreenReminderIds(trips) : const []));
});
