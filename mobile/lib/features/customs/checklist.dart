import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import 'advisor.dart';

/// The key a tick on [rec] is kept under. A recommendation with a topic is
/// known by its topic, severity and related items, so a re-run that words
/// the same advice differently keeps its tick; any other is known by its title. Use [checklistKeys] for a whole result.
String checklistKey(CustomsRecommendation rec) {
  final topic = rec.topic;
  if (topic == null) return rec.title;
  final items = [...rec.relatedItems]..sort();
  return ['topic:$topic', rec.severity.name, ...items].join('|');
}

/// The tick key of each of [recs], in their order: [checklistKey], with
/// `#2`, `#3` and on added to the second and later recommendations that
/// share one, so ticking one never ticks another.
List<String> checklistKeys(List<CustomsRecommendation> recs) {
  final seen = <String, int>{};
  final keys = <String>[];
  for (final rec in recs) {
    final key = checklistKey(rec);
    final n = seen[key] = (seen[key] ?? 0) + 1;
    keys.add(n == 1 ? key : '$key#$n');
  }
  return keys;
}

/// Ticked-off customs recommendations, keyed by trip id, then by the
/// recommendation's [checklistKey], in the `customs_checklist` record.
class CustomsChecklistStore {
  CustomsChecklistStore(this._store);

  final RecordStore _store;

  Map<String, Object?> _readStore() => {...?asMap(_store.readJson(StorageKeys.customsChecklist))};

  /// The recommendations ticked off for the trip, by [checklistKey].
  Map<String, bool> getCustomsChecklist(String tripId) => {
    for (final MapEntry(:key, :value) in (asMap(_readStore()[tripId]) ?? const {}).entries)
      if (value is bool) key: value,
  };

  /// Ticks the recommendation with tick [key] off, or back on, and returns
  /// the trip's checklist. Keys it doesn't know, such as those of an older
  /// result, are kept.
  Map<String, bool> setCustomsChecklistItem(String tripId, String key, bool done) {
    final store = _readStore();
    final tripItems = getCustomsChecklist(tripId);
    if (done) {
      tripItems[key] = true;
    } else {
      tripItems.remove(key);
    }
    store[tripId] = tripItems;
    _store.writeJson(StorageKeys.customsChecklist, store);
    return tripItems;
  }
}

final customsChecklistStoreProvider = Provider<CustomsChecklistStore>((ref) => CustomsChecklistStore(ref.watch(recordStoreProvider)));

/// The ticked-off recommendations of one trip, by [checklistKey]; follows changes.
final customsChecklistProvider = Provider.family<Map<String, bool>, String>((ref, tripId) {
  watchRecords(ref, [StorageKeys.customsChecklist]);
  return ref.watch(customsChecklistStoreProvider).getCustomsChecklist(tripId);
});
