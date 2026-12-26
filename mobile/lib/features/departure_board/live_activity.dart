/// The next flight as a Live Activity on the iPhone's lock screen and in
/// the Dynamic Island, started and updated from the app: without a push
/// server, the app can't start one while it is closed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../app_lock/app_lock.dart';
import 'board.dart';
import 'board_sync.dart';
import 'settings.dart';

/// How long before departure the app starts the Live Activity on its own
/// when it comes to the foreground.
const liveActivityLead = Duration(hours: 6);

/// The calls the iOS app answers, in `ios/Runner/FlightActivityChannel.swift`.
abstract interface class FlightActivities {
  /// Whether this phone can show one: iOS 16.1 or later, with Live
  /// Activities allowed for the app in its settings.
  Future<bool> available();

  /// Shows [snapshot]: updates the one running for its trip, or ends the
  /// others and starts one.
  Future<void> start(BoardSnapshot snapshot);

  /// Updates the one running for [snapshot]'s trip, and ends any for another trip. Starts none.
  Future<void> update(BoardSnapshot snapshot);

  /// Ends every one running.
  Future<void> end();
}

/// [FlightActivities] over the `flight_activity` channel.
class MethodChannelFlightActivities implements FlightActivities {
  const MethodChannelFlightActivities([this._channel = channel]);

  static const channel = MethodChannel('com.arsslensoft.bagtrail/flight_activity');

  final MethodChannel _channel;

  @override
  Future<bool> available() async => await _channel.invokeMethod<bool>('available') ?? false;

  @override
  Future<void> start(BoardSnapshot snapshot) => _channel.invokeMethod<void>('start', jsonEncode(snapshot.toJson()));

  @override
  Future<void> update(BoardSnapshot snapshot) => _channel.invokeMethod<void>('update', jsonEncode(snapshot.toJson()));

  @override
  Future<void> end() => _channel.invokeMethod<void>('end');
}

/// The Live Activities on iOS; null elsewhere. Tests override it.
final flightActivitiesProvider = Provider<FlightActivities?>((ref) => Platform.isIOS ? const MethodChannelFlightActivities() : null);

/// What to do with the Live Activity for [snapshot] at [now].
enum ActivityStep {
  /// Start one, or update the one running.
  start,

  /// Update the one running, without starting one.
  update,

  /// End any running.
  end,
}

/// Whether the board's flight belongs on the lock screen at [now]: started
/// within [liveActivityLead] of departure and in flight, kept up to date
/// once started from the trip page, and ended once it landed, with the app
/// lock on, or with the setting off.
ActivityStep activityStep(BoardSnapshot? snapshot, DateTime now, {required bool enabled}) {
  if (!enabled || snapshot == null || snapshot.private) return ActivityStep.end;
  return switch (snapshot.state) {
    BoardState.inFlight || BoardState.boarding => ActivityStep.start,
    BoardState.today when !snapshot.departure.subtract(liveActivityLead).isAfter(now) => ActivityStep.start,
    BoardState.today || BoardState.upcoming => ActivityStep.update,
    BoardState.landed => ActivityStep.end,
  };
}

/// The flight the Live Activity follows: the board's, or once that one has
/// landed, the next still to come. The board keeps a landed flight for
/// [landedHold], which on a layover would keep the connection off the lock
/// screen though it leaves within [liveActivityLead].
BoardSnapshot? activityFlight(BoardSnapshot? snapshot) {
  if (snapshot == null || snapshot.state != BoardState.landed) return snapshot;
  return snapshot.next.firstWhereOrNull((flight) => flight.state != BoardState.landed) ?? snapshot;
}

/// Starts, updates and ends the Live Activity. Never throws.
class FlightActivityController {
  FlightActivityController(this._activities);

  final FlightActivities? _activities;

  /// Calls run one after another.
  Future<void> _queue = Future.value();

  Future<void> _run(Future<void> Function(FlightActivities activities) call) {
    final activities = _activities;
    if (activities == null) return Future.value();
    return _queue = _queue.then((_) async {
      try {
        await call(activities);
      } on Object catch (err) {
        debugPrint('Could not update the Live Activity: $err');
      }
    });
  }

  /// Takes the step [activityStep] gives for [snapshot].
  Future<void> sync(BoardSnapshot? snapshot, DateTime now, {required bool enabled}) => _run(
    (activities) => switch (activityStep(snapshot, now, enabled: enabled)) {
      ActivityStep.start => activities.start(snapshot!),
      ActivityStep.update => activities.update(snapshot!),
      ActivityStep.end => activities.end(),
    },
  );

  /// Puts [snapshot] on the lock screen now, from the trip page.
  Future<void> show(BoardSnapshot snapshot) => _run((activities) => activities.start(snapshot));

  /// Ends any running, for the app lock and deleting the data.
  Future<void> end() => _run((activities) => activities.end());

  /// Whether the trip page can offer "Show on lock screen".
  Future<bool> available() async {
    try {
      return await _activities?.available() ?? false;
    } on Object catch (err) {
      debugPrint('Could not ask about Live Activities: $err');
      return false;
    }
  }
}

final flightActivityControllerProvider = Provider<FlightActivityController>(
  (ref) => FlightActivityController(ref.watch(flightActivitiesProvider)),
);

/// Whether the trip page can offer "Show on lock screen".
final liveActivityAvailableProvider = FutureProvider<bool>((ref) => ref.watch(flightActivityControllerProvider).available());

/// Keeps the Live Activity in step: watch it once, at the root of the app.
/// It runs now, after every change to the trips, the settings and the app
/// lock, and when the app comes back to the foreground.
final flightActivitySyncProvider = Provider<void>((ref) {
  final trips = ref.watch(tripsProvider);
  final luggages = ref.watch(luggagesProvider);
  final settings = ref.watch(boardSettingsProvider);
  final lock = ref.watch(appLockProvider);
  final private = lock.enabled;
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
  final now = ref.read(clockProvider)();
  final snapshot = activityFlight(boardSnapshot(trips, now, luggages: luggages, private: private));
  unawaited(ref.read(flightActivityControllerProvider).sync(snapshot, now, enabled: settings.liveActivityOn));
});
