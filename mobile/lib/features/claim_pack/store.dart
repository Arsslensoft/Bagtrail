import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/blob_store.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../core/time.dart';
import 'types.dart';

const _unset = Object();

/// Claim records, keyed by bag id, in the `claim_pack` record, and the
/// packed-bag photos and receipts in the claim photo store (`store.ts`).
/// Item photos live in the item photo store.
///
/// The Capacitor app loaded this key on first use rather than at start;
/// [RecordStore] reads every record when it opens, so there is nothing to load.
class ClaimPackStore {
  ClaimPackStore(this._store, this.photos, {this.now = DateTime.now});

  final RecordStore _store;

  /// Packed-bag photos and receipts (`AppStorage.claimPhotos`).
  final BlobStore photos;

  /// The clock, which tests fix.
  final DateTime Function() now;

  /// Every claim, by bag id; an unreadable record reads as none.
  Map<String, ClaimRecord> _readStore() => {
    for (final MapEntry(:key, :value) in (asMap(_store.readJson(StorageKeys.claimPack)) ?? const {}).entries)
      if (asMap(value) case final record?) key: ClaimRecord.fromJson(record),
  };

  void _writeStore(Map<String, ClaimRecord> records) =>
      _store.writeJson(StorageKeys.claimPack, {for (final MapEntry(:key, :value) in records.entries) key: value.toJson()});

  ClaimRecord _writeRecord(ClaimRecord record) {
    final saved = record.copyWith(updatedAt: isoString(now()));
    _writeStore({..._readStore(), record.luggageId: saved});
    return saved;
  }

  ClaimRecord getClaimRecord(String luggageId) =>
      _readStore()[luggageId] ??
      ClaimRecord(luggageId: luggageId, updatedAt: isoString(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)));

  /// Sets what happened to the bag. Fields left out stay; null clears one.
  ClaimRecord updateClaim(
    String luggageId, {
    Object? status = _unset,
    Object? fileReference = _unset,
    Object? reportedOn = _unset,
    Object? receivedOn = _unset,
    Object? deliveryAddress = _unset,
    Object? notes = _unset,
  }) => _writeRecord(
    getClaimRecord(luggageId).copyWith(
      status: status,
      fileReference: fileReference,
      reportedOn: reportedOn,
      receivedOn: receivedOn,
      deliveryAddress: deliveryAddress,
      notes: notes,
    ),
  );

  /// Adds the photo last, or at [index] to put back one just removed.
  ClaimRecord addPackedPhoto(String luggageId, String photoId, {int? index}) {
    final record = getClaimRecord(luggageId);
    final ids = [...record.packedPhotoIds]..insert((index ?? record.packedPhotoIds.length).clamp(0, record.packedPhotoIds.length), photoId);
    return _writeRecord(record.copyWith(packedPhotoIds: ids));
  }

  ClaimRecord removePackedPhoto(String luggageId, String photoId) {
    final record = getClaimRecord(luggageId);
    return _writeRecord(record.copyWith(packedPhotoIds: record.packedPhotoIds.where((id) => id != photoId).toList()));
  }

  /// Adds the expense, or replaces the one with the same id. Newest date first.
  ClaimRecord saveExpense(String luggageId, Expense expense) {
    final record = getClaimRecord(luggageId);
    final expenses = [...record.expenses.where((e) => e.id != expense.id), expense];
    // Stable, as JavaScript's sort is: costs of the same day keep the order they were added in.
    mergeSort(expenses, compare: (a, b) => b.date.compareTo(a.date));
    return _writeRecord(record.copyWith(expenses: expenses));
  }

  ClaimRecord removeExpense(String luggageId, String expenseId) {
    final record = getClaimRecord(luggageId);
    return _writeRecord(record.copyWith(expenses: record.expenses.where((e) => e.id != expenseId).toList()));
  }

  static List<String> _photoIdsOf(ClaimRecord record) => [
    ...record.packedPhotoIds,
    for (final expense in record.expenses) ?expense.receiptPhotoId,
  ];

  /// Drops the claims of bags that no longer exist, and deletes the photos no
  /// claim points to any more: receipts taken for a cost that was never saved,
  /// or the claims just dropped. Run once at start-up, with bags read whole
  /// (`TripsRepository.readableLuggages`). Does nothing while the claims'
  /// record is there but can't be read, decrypted or decoded: it would read
  /// as no claims, and every photo would go.
  Future<void> sweepClaimPack(Iterable<String> existingLuggageIds) async {
    if (_store.isUnreadable(StorageKeys.claimPack)) return;
    if (_store.get(StorageKeys.claimPack) != null && asMap(_store.readJson(StorageKeys.claimPack)) == null) return;
    final store = _readStore();
    final existing = existingLuggageIds.toSet();
    final gone = store.keys.where((id) => !existing.contains(id)).toList();
    if (gone.isNotEmpty) {
      gone.forEach(store.remove);
      _writeStore(store);
    }
    final referenced = {for (final record in store.values) ..._photoIdsOf(record)};
    await photos.delete((await photos.listIds()).where((id) => !referenced.contains(id)).toList());
  }
}

final claimPackStoreProvider = Provider<ClaimPackStore>(
  (ref) => ClaimPackStore(ref.watch(recordStoreProvider), ref.watch(appStorageProvider).claimPhotos, now: ref.watch(clockProvider)),
);

/// The bag's claim record (`useClaimRecord`). It rebuilds after every write,
/// so the store's return values need no setter.
final claimRecordProvider = Provider.family<ClaimRecord, String>((ref, luggageId) {
  watchRecords(ref, [StorageKeys.claimPack]);
  return ref.watch(claimPackStoreProvider).getClaimRecord(luggageId);
});

/// A packed-bag photo or receipt's bytes, or null when it is gone (`claimPhotoQueryKey`).
final claimPhotoProvider = FutureProvider.family<Uint8List?, String>(
  (ref, photoId) => ref.watch(claimPackStoreProvider).photos.load(photoId),
);
