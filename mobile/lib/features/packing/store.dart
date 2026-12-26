import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../core/time.dart';
import '../../data/trips_repository.dart';
import '../../utils/item_match.dart';
import 'types.dart';

/// Packing lists, keyed by trip id, in the `packing_lists` record, and the
/// traveller's own templates in `packing_templates` (`store.ts`).
///
/// The Capacitor app loaded these keys on first use rather than at start;
/// [RecordStore] reads every record when it opens, so there is nothing to load.
class PackingStore {
  PackingStore(this._store, {this.now = DateTime.now}) : _trips = TripsRepository(_store);

  final RecordStore _store;
  final TripsRepository _trips;

  /// The clock, which tests fix.
  final DateTime Function() now;

  /// Every list, by trip id; an unreadable record reads as none.
  Map<String, PackingList> _lists() => {
    for (final MapEntry(:key, :value) in (asMap(_store.readJson(StorageKeys.packingLists)) ?? const {}).entries)
      if (asMap(value) case final list?) key: PackingList.fromJson(list),
  };

  PackingList getPackingList(String tripId) =>
      _lists()[tripId] ?? PackingList(items: const [], updatedAt: isoString(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)));

  /// Saves the trip's items. Lists of deleted trips go with the write.
  PackingList setPackingItems(String tripId, List<PackingItem> items) {
    final list = PackingList(items: items, updatedAt: isoString(now()));
    final live = {for (final trip in _trips.trips()) trip.id};
    final kept = {..._lists(), tripId: list}..removeWhere((id, _) => !live.contains(id));
    _store.writeJson(StorageKeys.packingLists, {for (final MapEntry(:key, :value) in kept.entries) key: value.toJson()});
    return list;
  }

  /// Adds items to the list. One already on it by name keeps its place, its
  /// section and its tick, and takes the larger quantity.
  ({PackingList list, int added}) addPackingItems(String tripId, List<NewPackingItem> incoming) {
    final items = [...getPackingList(tripId).items];
    var added = 0;
    for (final item in incoming) {
      final name = item.name.trim();
      if (name.isEmpty) continue;
      final key = nameKey(name);
      final at = items.indexWhere((i) => nameKey(i.name) == key);
      if (at == -1) {
        items.add(
          PackingItem(
            id: generateId(),
            name: name,
            quantity: item.quantity < 1 ? 1 : item.quantity,
            category: item.category,
            reason: item.reason,
          ),
        );
        added += 1;
      } else if (item.quantity > items[at].quantity) {
        items[at] = items[at].copyWith(quantity: item.quantity);
      }
    }
    return (list: setPackingItems(tripId, items), added: added);
  }

  /// Applies [change] to the item with [id]. Its id stays.
  PackingList updatePackingItem(String tripId, String id, PackingItem Function(PackingItem item) change) =>
      setPackingItems(tripId, [for (final item in getPackingList(tripId).items) item.id == id ? change(item) : item]);

  PackingList removePackingItem(String tripId, String id) =>
      setPackingItems(tripId, getPackingList(tripId).items.where((item) => item.id != id).toList());

  List<PackingTemplate> getSavedTemplates() => [
    for (final entry in asList(_store.readJson(StorageKeys.packingTemplates)))
      if (asMap(entry) case final template?) PackingTemplate.fromJson(template),
  ];

  /// Saves the items as a template under [name], replacing one of the same name.
  List<PackingTemplate> saveTemplate(String name, List<NewPackingItem> items) {
    final trimmed = name.trim();
    final template = PackingTemplate(
      id: generateId(),
      name: trimmed,
      // Why an item was suggested belongs to that trip, not to the template.
      items: [for (final item in items) NewPackingItem(name: item.name, quantity: item.quantity, category: item.category)],
    );
    final others = getSavedTemplates().where((t) => t.name.toLowerCase() != trimmed.toLowerCase());
    return _saveTemplates([template, ...others]);
  }

  List<PackingTemplate> deleteTemplate(String id) => _saveTemplates(getSavedTemplates().where((t) => t.id != id).toList());

  List<PackingTemplate> _saveTemplates(List<PackingTemplate> templates) {
    _store.writeJson(StorageKeys.packingTemplates, [for (final template in templates) template.toJson()]);
    return templates;
  }
}

final packingStoreProvider = Provider<PackingStore>((ref) => PackingStore(ref.watch(recordStoreProvider), now: ref.watch(clockProvider)));

/// The trip's packing list (`usePackingList`). It rebuilds after every
/// write, so the store's return values need no setter.
final packingListProvider = Provider.family<PackingList, String>((ref, tripId) {
  watchRecords(ref, [StorageKeys.packingLists]);
  return ref.watch(packingStoreProvider).getPackingList(tripId);
});

/// The traveller's own templates, newest first (`useSavedTemplates`).
final savedTemplatesProvider = Provider<List<PackingTemplate>>((ref) {
  watchRecords(ref, [StorageKeys.packingTemplates]);
  return ref.watch(packingStoreProvider).getSavedTemplates();
});
