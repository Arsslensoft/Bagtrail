/// What tag guard's screens share: the trip with its bags and record, and
/// where the phone is (`useGuardTrip.ts`). The settings and their setter
/// are `guardSettingsProvider` and `guardSettingsStoreProvider` in
/// `settings.dart`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/trips_repository.dart';
import '../../../models/luggage.dart';
import '../../../models/trip.dart';
import '../checks.dart' show AirportDistance;
import '../location.dart';
import '../models.dart';
import '../seal.dart';
import '../store.dart';

/// A trip, its bags and its tag guard record. [trip] is null once the trip is gone.
typedef GuardTrip = ({Trip? trip, List<Luggage> luggages, GuardRecord record});

/// The trip, its bags and its tag guard record (`useGuardTrip`). Records
/// are read before the first frame and every provider here rebuilds after a
/// write, so there is nothing to wait for and no setter to call.
final guardTripProvider = Provider.family<GuardTrip, String>(
  (ref, tripId) => (
    trip: ref.watch(tripProvider(tripId)),
    luggages: ref.watch(tripLuggagesProvider(tripId)),
    record: ref.watch(guardRecordProvider(tripId)),
  ),
);

/// Where the phone was found, if it was.
sealed class LocationState {
  const LocationState();

  /// The fix, once found.
  GeoFix? get fix => null;
}

class Locating extends LocationState {
  const Locating();
}

/// Location is off, refused or too slow.
class LocationOff extends LocationState {
  const LocationOff();
}

class LocationFound extends LocationState {
  const LocationFound(this.found, {this.distance});

  final GeoFix found;

  /// How far the phone is from the departure airport; null until known, or when the airport's position is unknown.
  final AirportDistance? distance;

  @override
  GeoFix get fix => found;
}

/// Finds the phone once when a wizard opens, and how far it is from the
/// departure airport (`useDeskLocation`). [retry] looks again.
class DeskLocation extends Notifier<LocationState> {
  DeskLocation(this.tripId);

  final String tripId;

  @override
  LocationState build() {
    final airport = ref.watch(tripProvider(tripId).select((trip) => trip?.fromAirportCode));
    // An answer that comes after the wizard closed, or after a retry, is dropped.
    var active = true;
    ref.onDispose(() => active = false);
    unawaited(_locate(airport, () => active));
    return const Locating();
  }

  Future<void> _locate(String? airport, bool Function() active) async {
    final locator = ref.read(guardLocatorProvider);
    final fix = await locator.getCurrentFix();
    if (!active()) return;
    if (fix == null) {
      state = const LocationOff();
      return;
    }
    state = LocationFound(fix);
    final distance = await locator.airportDistance(fix, airport);
    if (active()) state = LocationFound(fix, distance: distance);
  }

  /// Looks for the phone again.
  void retry() => ref.invalidateSelf();
}

final deskLocationProvider = NotifierProvider.autoDispose.family<DeskLocation, LocationState, String>(DeskLocation.new);

/// Where the record says the desk is, once the traveller leaves the desk
/// step for the seal: the fix the step [found], while it is fresh. The step
/// can open at home, and its fix stays for as long as the wizard does, so
/// an older one could put where the traveller lives in the seal and the
/// report. A location saved before stays while it is fresh, or once a seal
/// made at the desk holds it; any other is cleared.
GeoFix? deskFixToKeep(GuardRecord record, GeoFix? found, {required DateTime now}) {
  final saved = record.desk?.location;
  // The same fix as saved, kept when it was fresh.
  if (found != null && (isFresh(found, now: now) || found.at == saved?.at)) return found;
  if (saved == null || isFresh(saved, now: now)) return saved;
  bool holds(Seal seal) {
    try {
      return !isHomeSeal(seal) && parseManifest(seal).desk?.location?.at == saved.at;
    } on FormatException {
      return false;
    }
  }

  return record.seals.any(holds) ? saved : null;
}
