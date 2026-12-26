import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../tag_guard/store.dart';
import '../tag_guard/tidy.dart';

/// What deleting the trip does beyond its bags, for its confirmation: its
/// sealed tag guard record goes with it ([deleteTrip]). Null when it has none.
String? tripDeleteNote(WidgetRef ref, String tripId) =>
    holdsEvidence(ref.watch(guardRecordProvider(tripId))) ? 'Its sealed tag guard record goes too, with its photos and videos.' : null;

/// Deletes a trip, and its tag guard record with its photos and videos.
void deleteTrip(WidgetRef ref, String tripId) {
  ref.read(tripsRepositoryProvider).deleteTrip(tripId);
  unawaited(ref.read(guardCleanupProvider).deleteRecord(tripId));
}
