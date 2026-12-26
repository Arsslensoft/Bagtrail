/// This phone's records as backups are made from and restored into: what
/// each record's newest write is, merged by last write wins.
///
/// Beside the records themselves, the `backup_state` record keeps for each
/// record id the timestamp of its newest write, a fingerprint of what it
/// held then, and the local sequence number at which this phone stored it. Edits are found by fingerprint when
/// a backup is made or restored, so the screens needn't know about backups.
/// A deleted record stays as a tombstone, for good, so an older backup
/// doesn't bring it back.
library;

import 'package:flutter/foundation.dart';

import '../../core/json.dart';
import '../../core/storage/record_store.dart';
import 'clock.dart';
import 'records.dart';

/// The record store key of the merge state.
const mergeStateKey = 'backup_state';

/// The most records this phone keeps of one trip, the trip, its bags and
/// items and their tombstones together. A trip has a few hundred, and
/// tombstones stay for good, so this leaves years of room; past it, records
/// new to this phone are refused, so a doctored file can't fill the phone
/// with made-up items.
const maxRecordsPerTrip = 20000;

/// One record's newest write, as this phone has it.
@immutable
class IndexEntry {
  const IndexEntry(this.ts, this.seq, this.hash);

  final Hlc ts;

  /// When this phone stored it, in its own count of stores.
  final int seq;

  /// The [fingerprint] of what it holds; null for a tombstone.
  final String? hash;

  bool get deleted => hash == null;

  static IndexEntry? fromJson(Object? json) {
    final list = asList(json);
    final ts = list.isNotEmpty ? Hlc.tryParse(list[0]) : null;
    final seq = list.length > 1 ? asInt(list[1]) : null;
    if (ts == null || seq == null) return null;
    return IndexEntry(ts, seq, list.length > 2 ? asString(list[2]) : null);
  }

  List<Object?> toJson() => ['$ts', seq, ?hash];
}

/// The records are sealed by the app lock, and would look deleted.
class RecordsLockedError extends StateError {
  RecordsLockedError() : super('The app is locked.');
}

/// This phone's records and their merge state.
class Replica {
  Replica(this._store, {String node = 'local', DateTime Function()? wall}) : _local = LocalRecords(_store) {
    final json = asMap(_store.readJson(mergeStateKey)) ?? const {};
    _clock = HybridClock(node: node, last: Hlc.tryParse(json['clock']), wall: wall);
    _seq = asInt(json['seq']) ?? 0;
    for (final MapEntry(:key, :value) in (asMap(json['records']) ?? const {}).entries) {
      if (IndexEntry.fromJson(value) case final entry?) _entries[key] = entry;
    }
  }

  final RecordStore _store;
  final LocalRecords _local;
  late final HybridClock _clock;
  int _seq = 0;
  final Map<String, IndexEntry> _entries = {};

  HybridClock get clock => _clock;

  /// Every record's newest write, by id.
  Map<String, IndexEntry> get entries => Map.unmodifiable(_entries);

  /// Stamps every record that changed since the last scan with a new
  /// timestamp, and every one that is gone with a tombstone. Returns
  /// whether anything changed. Throws [RecordsLockedError] while records are
  /// sealed, which would otherwise read as deleted.
  bool scan() {
    if (_store.hasSealed) throw RecordsLockedError();
    final current = _local.read();
    var changed = false;
    for (final MapEntry(key: id, :value) in current.entries) {
      final hash = fingerprint(value);
      final entry = _entries[id];
      if (entry != null && entry.hash == hash) continue;
      _entries[id] = IndexEntry(_clock.tick(), ++_seq, hash);
      changed = true;
    }
    for (final MapEntry(key: id, value: entry) in _entries.entries.toList()) {
      if (entry.deleted || current.containsKey(id)) continue;
      _entries[id] = IndexEntry(_clock.tick(), ++_seq, null);
      changed = true;
    }
    if (changed) _save();
    return changed;
  }

  /// Every record, tombstones included, trips before their bags and bags
  /// before their items, each kind in the order this phone stored them.
  List<BackupRecord> records() {
    scan();
    final current = _local.read();
    final records = [
      for (final MapEntry(key: text, value: entry) in _entries.entries)
        if (RecordId.tryParse(text) case final id?)
          (id: id, seq: entry.seq, record: BackupRecord(text, entry.ts, entry.deleted ? null : current[text])),
    ];
    records.sort((a, b) {
      final byKind = a.id.kind.index.compareTo(b.id.kind.index);
      return byKind != 0 ? byKind : a.seq.compareTo(b.seq);
    });
    return [for (final r in records) r.record];
  }

  /// Merges [records] from a backup: each one newer than this phone's copy
  /// wins and is written. Returns the ids that changed here.
  ///
  /// Local edits not yet scanned are stamped first, so an older record
  /// can't overwrite them. Throws [ClockAheadError], before writing
  /// anything, when a record is more than [maxClockAhead] ahead of this
  /// phone's clock, so it neither wins nor moves the clock.
  ///
  /// Whoever made the file, records are left out under an id not written as
  /// [RecordId] writes it, holding more than [fitsRecord] allows, with a
  /// counter [HybridClock.leavesRoom] refuses, or new to a trip that has
  /// [maxRecordsPerTrip] already.
  Set<String> receive(Iterable<BackupRecord> records) {
    scan();
    final winners = <String, BackupRecord>{};
    Map<String, int>? perTrip;
    for (final record in records) {
      final id = RecordId.tryParse(record.id);
      if (id == null || !fitsRecord(id, record.data) || !HybridClock.leavesRoom(record.ts)) continue;
      _clock.checkNotAhead(record.ts);
      // The one spelling of the id, which [tryParse] holds it to, so the
      // record is stored and looked up under the same one.
      final key = '$id';
      final entry = _entries[key];
      final best = winners[key]?.ts ?? entry?.ts;
      // Older, or the same write again.
      if (best != null && !(record.ts > best)) continue;
      if (best == null) {
        final counts = perTrip ??= _countByTrip();
        final count = counts[id.tripId] ?? 0;
        if (count >= maxRecordsPerTrip) continue;
        counts[id.tripId] = count + 1;
      }
      winners[key] = record;
    }
    if (winners.isEmpty) return const {};

    final placed = _local.write({for (final MapEntry(:key, :value) in winners.entries) key: value.data});
    final current = _local.read();
    for (final id in placed) {
      final record = winners[id]!;
      _clock.receive(record.ts);
      final data = current[id];
      _entries[id] = IndexEntry(record.ts, ++_seq, data == null ? null : fingerprint(data));
    }
    _save();
    // A write may have removed more than it named, like a deleted trip's bags.
    scan();
    return placed;
  }

  /// How many records this phone keeps of each trip, by trip id.
  Map<String, int> _countByTrip() {
    final counts = <String, int>{};
    for (final text in _entries.keys) {
      if (RecordId.tryParse(text)?.tripId case final tripId?) counts[tripId] = (counts[tripId] ?? 0) + 1;
    }
    return counts;
  }

  void _save() => _store.writeJson(mergeStateKey, {
    'v': 1,
    'clock': '${_clock.last}',
    'seq': _seq,
    'records': {for (final MapEntry(:key, :value) in _entries.entries) key: value.toJson()},
  });
}
