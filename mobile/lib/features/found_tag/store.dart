import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import 'types.dart';

/// The bags' "if found" tags, keyed by luggage id, in the `found_tags` record.
class FoundTagStore {
  const FoundTagStore(this._store);

  final RecordStore _store;

  /// Every tag, by luggage id; an unreadable record reads as none.
  Map<String, FoundTag> _read() => {
    for (final MapEntry(:key, :value) in (asMap(_store.readJson(StorageKeys.foundTags)) ?? const {}).entries)
      if (asMap(value) case final tag?) key: FoundTag.fromJson(tag),
  };

  void _write(Map<String, FoundTag> tags) =>
      _store.writeJson(StorageKeys.foundTags, {for (final MapEntry(:key, :value) in tags.entries) key: value.toJson()});

  FoundTag? tagOf(String luggageId) => _read()[luggageId];

  List<FoundTag> tags() => _read().values.toList();

  void save(FoundTag tag) => _write({..._read(), tag.luggageId: tag});

  void remove(String luggageId) => _write(_read()..remove(luggageId));

  /// The name and contact details of the tag made last, to start another
  /// bag's from.
  FoundTag? get latest {
    final made = tags()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return made.isEmpty ? null : made.last;
  }
}

final foundTagStoreProvider = Provider<FoundTagStore>((ref) => FoundTagStore(ref.watch(recordStoreProvider)));

/// A bag's tag, or null when it has none.
final foundTagProvider = Provider.family<FoundTag?, String>((ref, luggageId) {
  watchRecords(ref, [StorageKeys.foundTags]);
  return ref.watch(foundTagStoreProvider).tagOf(luggageId);
});
