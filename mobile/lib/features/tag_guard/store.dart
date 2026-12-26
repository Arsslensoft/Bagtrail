/// Tag guard's records, one per trip, kept in the `tag_guard` record: a JSON
/// object of records keyed by trip id. Every change also goes into the
/// record's event chain.
library;

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../core/time.dart';
import 'events.dart';
import 'models.dart';

const _unset = Object();

/// When the record of a trip that has none yet reads as last changed.
final _epoch = isoString(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));

/// A change the record can't take, such as editing a sealed record. Its
/// [message] is written for the traveller.
class GuardRecordError implements Exception {
  const GuardRecordError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The seal in force: the last one, unless the traveller unsealed it to make changes.
Seal? currentSeal(GuardRecord record) {
  final last = record.seals.lastOrNull;
  return last != null && last.supersededAt == null ? last : null;
}

/// Some of a bag's details to change. A detail left out stays as it is; one
/// given as null clears it, and goes into the chain as null so the event
/// shows it was removed.
class BagDetails {
  BagDetails({
    Object? checked = _unset,
    Object? tagNumber = _unset,
    Object? tagFrom = _unset,
    Object? weightKg = _unset,
    Object? weightFrom = _unset,
    Object? homeWeightKg = _unset,
    Object? marks = _unset,
    Object? closure = _unset,
  }) : _values = {
         if (!identical(checked, _unset)) 'checked': checked as bool?,
         if (!identical(tagNumber, _unset)) 'tagNumber': tagNumber as String?,
         if (!identical(tagFrom, _unset)) 'tagFrom': tagFrom as ValueFrom?,
         if (!identical(weightKg, _unset)) 'weightKg': (weightKg as num?)?.toDouble(),
         if (!identical(weightFrom, _unset)) 'weightFrom': weightFrom as ValueFrom?,
         if (!identical(homeWeightKg, _unset)) 'homeWeightKg': (homeWeightKg as num?)?.toDouble(),
         if (!identical(marks, _unset)) 'marks': marks as String?,
         if (!identical(closure, _unset)) 'closure': closure as Closure?,
       };

  BagDetails._(this._values);

  final Map<String, Object?> _values;

  /// These details and [other]'s, with [other]'s where both give one.
  BagDetails merge(BagDetails other) => BagDetails._({..._values, ...other._values});

  /// The details given, by their names in the record.
  Iterable<String> get keys => _values.keys;

  bool get isEmpty => _values.isEmpty;

  bool has(String key) => _values.containsKey(key);

  bool? get checked => _values['checked'] as bool?;
  String? get tagNumber => _values['tagNumber'] as String?;
  ValueFrom? get tagFrom => _values['tagFrom'] as ValueFrom?;
  double? get weightKg => _values['weightKg'] as double?;
  ValueFrom? get weightFrom => _values['weightFrom'] as ValueFrom?;
  double? get homeWeightKg => _values['homeWeightKg'] as double?;
  String? get marks => _values['marks'] as String?;
  Closure? get closure => _values['closure'] as Closure?;

  /// The details given, as JSON, with null for each one cleared.
  JsonMap toJson() => {
    for (final MapEntry(:key, :value) in _values.entries)
      key: switch (value) {
        final ValueFrom from => from.name,
        final Closure closure => closure.toJson(),
        _ => value,
      },
  };

  /// [bag] with these details changed.
  BagEvidence applyTo(BagEvidence bag) => bag.copyWith(
    checked: has('checked') ? checked : bag.checked,
    tagNumber: has('tagNumber') ? tagNumber : bag.tagNumber,
    tagFrom: has('tagFrom') ? tagFrom : bag.tagFrom,
    weightKg: has('weightKg') ? weightKg : bag.weightKg,
    weightFrom: has('weightFrom') ? weightFrom : bag.weightFrom,
    homeWeightKg: has('homeWeightKg') ? homeWeightKg : bag.homeWeightKg,
    marks: has('marks') ? marks : bag.marks,
    closure: has('closure') ? closure : bag.closure,
  );

  @override
  String toString() => 'BagDetails(${toJson()})';
}

/// What a deleted record leaves behind for the caller to clean up.
class DeletedRecord {
  const DeletedRecord({required this.photoIds, required this.videos});

  final List<String> photoIds;
  final List<({String id, String mimeType})> videos;
}

/// Tag guard records, keyed by trip id, in [StorageKeys.tagGuard].
class GuardStore {
  GuardStore(this._store, {this.now = DateTime.now});

  final RecordStore _store;

  /// The clock, which tests fix.
  final DateTime Function() now;

  String _nowIso() => isoString(now());

  /// The stored records as JSON, by trip id; empty when the record is not JSON.
  JsonMap _readStore() => asMap(_store.readJson(StorageKeys.tagGuard)) ?? {};

  GuardRecord _writeRecord(GuardRecord record) {
    final saved = record.copyWith(updatedAt: _nowIso());
    _store.writeJson(StorageKeys.tagGuard, {..._readStore(), record.tripId: saved.toJson()});
    return saved;
  }

  GuardRecord getGuardRecord(String tripId) => GuardRecord.fromJson(_readStore()[tripId]) ?? GuardRecord(tripId: tripId, updatedAt: _epoch);

  /// Saves [change] applied to the stored record, with one event for it in the chain.
  GuardRecord _update(String tripId, GuardEventType type, JsonMap data, GuardRecord Function(GuardRecord record) change) {
    final record = change(getGuardRecord(tripId));
    return _writeRecord(record.copyWith(events: appendEvent(record.events, type, data, _nowIso())));
  }

  /// Like [_update], for what was recorded at check-in, which a seal freezes.
  GuardRecord _updateUnsealed(String tripId, GuardEventType type, JsonMap data, GuardRecord Function(GuardRecord record) change) =>
      _update(tripId, type, data, (record) {
        if (currentSeal(record) != null) throw const GuardRecordError('This record is sealed. Unseal it to make changes.');
        return change(record);
      });

  /// [record] with [change] applied to one bag's evidence, which moves to the end of the list.
  GuardRecord _withBag(GuardRecord record, String luggageId, BagEvidence Function(BagEvidence bag) change) {
    final existing = record.bags.firstWhereOrNull((b) => b.luggageId == luggageId) ?? BagEvidence(luggageId: luggageId);
    return record.copyWith(bags: [...record.bags.where((b) => b.luggageId != luggageId), change(existing)]);
  }

  /// The bags going in the hold. Bags not picked stay in the record, marked as not checked.
  GuardRecord selectBags(String tripId, List<String> luggageIds) =>
      _updateUnsealed(tripId, GuardEventType.bags, {'selected': luggageIds}, (record) {
        final known = {...record.bags.map((b) => b.luggageId), ...luggageIds};
        var next = record.copyWith(selected: luggageIds);
        for (final id in known) {
          next = _withBag(next, id, (bag) => bag.copyWith(checked: luggageIds.contains(id)));
        }
        return next;
      });

  /// Changes the desk number, where the phone was, or both. One left out
  /// stays as it is; a desk given as null clears it.
  GuardRecord updateDesk(String tripId, {Object? desk = _unset, Object? location = _unset}) {
    final hasDesk = !identical(desk, _unset);
    final hasLocation = !identical(location, _unset);
    final deskNumber = hasDesk ? desk as String? : null;
    final fix = hasLocation ? location as GeoFix? : null;
    return _updateUnsealed(
      tripId,
      GuardEventType.desk,
      {'desk': ?deskNumber, 'location': ?fix?.toJson()},
      (record) => record.copyWith(
        desk: DeskInfo(desk: hasDesk ? deskNumber : record.desk?.desk, location: hasLocation ? fix : record.desk?.location),
      ),
    );
  }

  /// Changes some of a bag's details.
  GuardRecord updateBagEvidence(String tripId, String luggageId, BagDetails data) => _updateUnsealed(tripId, GuardEventType.details, {
    'bag': luggageId,
    ...data.toJson(),
  }, (record) => _withBag(record, luggageId, data.applyTo));

  static JsonMap _photoEvent(String luggageId, GuardPhoto photo) => {
    'bag': luggageId,
    'kind': photo.kind.name,
    'sha256': photo.sha256,
    'source': ?photo.source?.name,
    'takenAt': photo.takenAt,
  };

  GuardRecord addBagPhoto(String tripId, String luggageId, GuardPhoto photo) => _updateUnsealed(
    tripId,
    GuardEventType.photoAdded,
    _photoEvent(luggageId, photo),
    (record) => _withBag(record, luggageId, (bag) => bag.copyWith(photos: [...bag.photos, photo])),
  );

  GuardRecord removeBagPhoto(String tripId, String luggageId, String photoId) {
    final photo = getGuardRecord(tripId).bags
        .firstWhereOrNull((b) => b.luggageId == luggageId)
        ?.photos
        .firstWhereOrNull((p) => p.id == photoId);
    return _updateUnsealed(tripId, GuardEventType.photoRemoved, {
      'bag': luggageId,
      'kind': ?photo?.kind.name,
      'sha256': ?photo?.sha256,
    }, (record) => _withBag(record, luggageId, (bag) => bag.copyWith(photos: bag.photos.where((p) => p.id != photoId).toList())));
  }

  GuardRecord addBagVideo(String tripId, String luggageId, GuardVideo video) => _updateUnsealed(tripId, GuardEventType.videoAdded, {
    'bag': luggageId,
    'sha256': video.sha256,
    'source': video.source.name,
    'takenAt': video.takenAt,
    'durationS': ?video.durationS,
  }, (record) => _withBag(record, luggageId, (bag) => bag.copyWith(videos: [...?bag.videos, video])));

  GuardRecord removeBagVideo(String tripId, String luggageId, String videoId) {
    final video = getGuardRecord(tripId).bags
        .firstWhereOrNull((b) => b.luggageId == luggageId)
        ?.videos
        ?.firstWhereOrNull((v) => v.id == videoId);
    return _updateUnsealed(tripId, GuardEventType.videoRemoved, {
      'bag': luggageId,
      'sha256': ?video?.sha256,
    }, (record) => _withBag(record, luggageId, (bag) => bag.copyWith(videos: [...?bag.videos?.where((v) => v.id != videoId)])));
  }

  /// Adds a seal as the next version, with this phone's [signature].
  GuardRecord addSeal(String tripId, SealDraft seal, {SealSignature? signature}) {
    final version = getGuardRecord(tripId).seals.length + 1;
    return _updateUnsealed(
      tripId,
      GuardEventType.sealed,
      {'version': version, 'sha256': seal.sha256},
      (record) => record.copyWith(
        seals: [
          ...record.seals,
          Seal(version: version, sealedAt: seal.sealedAt, manifest: seal.manifest, sha256: seal.sha256, signature: signature),
        ],
      ),
    );
  }

  /// Opens the record for changes. The seal stays in the history, marked as
  /// superseded. [reason] says why, when it is not to make changes: `desk`
  /// when the seal made at home is followed by the desk, `later` when a photo
  /// taken after the airport is added.
  GuardRecord unseal(String tripId, {String? reason}) {
    final seal = currentSeal(getGuardRecord(tripId));
    if (seal == null) throw const GuardRecordError('This record is not sealed.');
    return _update(
      tripId,
      GuardEventType.unsealed,
      {'version': seal.version, 'for': ?reason},
      (record) =>
          record.copyWith(seals: [for (final s in record.seals) s.version == seal.version ? s.copyWith(supersededAt: _nowIso()) : s]),
    );
  }

  /// Adds this phone's [signature] to a seal version that has none.
  GuardRecord signSeal(String tripId, int version, SealSignature signature) => _update(tripId, GuardEventType.signed, {
    'version': version,
  }, (record) => record.copyWith(seals: [for (final s in record.seals) s.version == version ? s.copyWith(signature: signature) : s]));

  /// Notes that the current seal went out, and how ([via]), [at] the given
  /// time or now. [to] is the contact's name, when the traveller said it
  /// went to them; it stays in the record and out of the chain, and a later
  /// send to someone else keeps it, since they still hold their copy.
  GuardRecord markShared(String tripId, String via, {String? at, String? to}) {
    final seal = currentSeal(getGuardRecord(tripId));
    if (seal == null) throw const GuardRecordError('Seal the record before sending it.');
    final sharedAt = at ?? _nowIso();
    return _update(
      tripId,
      GuardEventType.shared,
      {'version': seal.version, 'via': via},
      (record) => record.copyWith(
        seals: [for (final s in record.seals) s.version == seal.version ? s.copyWith(sharedAt: sharedAt, sentTo: to ?? s.sentTo) : s],
      ),
    );
  }

  /// Notes that what went out last went [to] the contact, once the traveller
  /// said so. Not a change of its own: [markShared] put the sending in the chain.
  GuardRecord noteSentTo(String tripId, String to) {
    final record = getGuardRecord(tripId);
    final seal = currentSeal(record);
    if (seal == null || (seal.sharedAt ?? '').isEmpty) return record;
    return _writeRecord(record.copyWith(seals: [for (final s in record.seals) s.version == seal.version ? s.copyWith(sentTo: to) : s]));
  }

  GuardRecord addArrivalCheck(String tripId, ArrivalCheck check) => _update(tripId, GuardEventType.arrival, {
    'outcome': check.outcome.json,
    'bag': ?check.luggageId,
    'scannedTag': ?check.scannedTag,
    'tagFrom': ?check.tagFrom?.name,
    'weightKg': ?check.weightKg,
    'closureIntact': ?check.closureIntact,
    'closureState': ?check.closureState?.name,
    'closureNumberMatches': ?check.closureNumberMatches,
    'photos': ?check.photos?.map((p) => {'kind': p.kind.name, 'sha256': p.sha256}).toList(),
  }, (record) => record.copyWith(arrivals: [...record.arrivals, check]));

  /// Adds a photo taken after the airport to the carousel check at [index].
  GuardRecord addArrivalPhoto(String tripId, int index, GuardPhoto photo) {
    final check = getGuardRecord(tripId).arrivals.elementAtOrNull(index);
    if (check == null) throw const GuardRecordError('That carousel check is gone.');
    return _update(tripId, GuardEventType.arrivalPhotoAdded, {
      'bag': ?check.luggageId,
      'check': check.at,
      'kind': photo.kind.name,
      'sha256': photo.sha256,
      'takenAt': photo.takenAt,
    }, (record) => record.copyWith(arrivals: [for (final (i, c) in record.arrivals.indexed) i == index ? c.withLaterPhoto(photo) : c]));
  }

  /// Replaces the arrival seal: it is redone whenever a carousel check is
  /// added or changed. A signed one over other checks than [seal] is kept
  /// with the earlier ones.
  GuardRecord setArrivalSeal(String tripId, ArrivalSeal seal) =>
      _update(tripId, GuardEventType.arrivalSealed, {'sha256': seal.sha256}, (record) {
        final replaced = record.arrivalSeal;
        final keep = replaced != null && replaced.signature != null && _sealedChecks(replaced) != _sealedChecks(seal);
        return record.copyWith(arrivalSeal: seal, earlierArrivalSeals: keep ? [...?record.earlierArrivalSeals, replaced] : null);
      });

  /// The carousel checks an arrival seal covers, as canonical JSON.
  static String _sealedChecks(ArrivalSeal seal) {
    try {
      return canonicalJson(asMap(jsonDecode(seal.manifest))?['arrivals']);
    } on FormatException {
      return '';
    }
  }

  GuardRecord logCctvRequest(String tripId, String via) => _update(tripId, GuardEventType.cctvRequested, {'via': via}, (record) => record);

  /// The trips that have a record.
  List<String> guardRecordTripIds() => [..._readStore().keys];

  /// Removes the trip's record and returns what it referenced.
  DeletedRecord deleteGuardRecord(String tripId) {
    final store = {..._readStore()};
    final record = GuardRecord.fromJson(store[tripId]);
    store.remove(tripId);
    _store.writeJson(StorageKeys.tagGuard, store);
    final bags = record?.bags ?? const <BagEvidence>[];
    return DeletedRecord(
      photoIds: [
        for (final bag in bags) ...bag.photos.map((p) => p.id),
        for (final check in record?.arrivals ?? const <ArrivalCheck>[]) ...[
          ...?check.photos?.map((p) => p.id),
          ...?check.laterPhotos?.map((p) => p.id),
        ],
      ],
      videos: [for (final bag in bags) ...?bag.videos?.map((v) => (id: v.id, mimeType: v.mimeType))],
    );
  }
}

final guardStoreProvider = Provider<GuardStore>((ref) => GuardStore(ref.watch(recordStoreProvider), now: ref.watch(clockProvider)));

/// The trip's tag guard record, rebuilt whenever the store writes
/// (`useGuardRecord`). Records are read once at app start, so there is
/// nothing to wait for.
final guardRecordProvider = Provider.family<GuardRecord, String>((ref, tripId) {
  watchRecords(ref, [StorageKeys.tagGuard]);
  return ref.watch(guardStoreProvider).getGuardRecord(tripId);
});
