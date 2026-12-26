import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../data/trips_repository.dart';
import 'return_check.dart';

/// Items ticked or left behind by hand, keyed by return trip id, in the
/// `return_checks` record (`store.ts`).
///
/// The Capacitor app loaded this key on first use rather than at start;
/// [RecordStore] reads every record when it opens, so there is nothing to load.
class ReturnCheckStore {
  ReturnCheckStore(this._store) : _trips = TripsRepository(_store);

  final RecordStore _store;
  final TripsRepository _trips;

  /// Every trip's marks; an unreadable record reads as none.
  Map<String, ReturnMarks> _marks() => {
    for (final MapEntry(:key, :value) in (asMap(_store.readJson(StorageKeys.returnChecks)) ?? const {}).entries)
      if (asMap(value) case final marks?) key: ReturnMarks.fromJson(marks),
  };

  ReturnMarks getReturnMarks(String tripId) => _marks()[tripId] ?? const ReturnMarks();

  /// Ticks an item, marks it as staying behind, or (null) clears both.
  ReturnMarks setReturnMark(String tripId, String key, ReturnMark? mark) {
    final current = getReturnMarks(tripId);
    final ticked = current.ticked.where((k) => k != key).toList();
    final leaving = current.leaving.where((k) => k != key).toList();
    switch (mark) {
      case ReturnMark.ticked:
        ticked.add(key);
      case ReturnMark.leaving:
        leaving.add(key);
      case null:
        break;
    }
    final next = ReturnMarks(ticked: ticked, leaving: leaving);
    // Marks of deleted trips go with the next write.
    final live = {for (final trip in _trips.trips()) trip.id};
    final kept = {..._marks(), tripId: next}..removeWhere((id, _) => !live.contains(id));
    _store.writeJson(StorageKeys.returnChecks, {for (final MapEntry(:key, :value) in kept.entries) key: value.toJson()});
    return next;
  }
}

final returnCheckStoreProvider = Provider<ReturnCheckStore>((ref) => ReturnCheckStore(ref.watch(recordStoreProvider)));

/// The return trip's marks (`useReturnMarks`). It rebuilds after every
/// write, so marking is just `ref.read(returnCheckStoreProvider).setReturnMark(...)`.
final returnMarksProvider = Provider.family<ReturnMarks, String>((ref, tripId) {
  watchRecords(ref, [StorageKeys.returnChecks]);
  return ref.watch(returnCheckStoreProvider).getReturnMarks(tripId);
});
