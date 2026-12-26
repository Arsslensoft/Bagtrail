/// The app's data as the records a backup holds: one per trip, bag and
/// item. [LocalRecords] reads them out of the record store and writes the
/// ones that won a merge back into it, so screens and providers keep the
/// shape they have.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/json.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import 'clock.dart';

/// What each record holds, in the order a batch is applied: a bag's trip
/// before the bag, and its bag before an item.
enum RecordKind {
  /// The trip, with its packing list, customs checklist and return-check marks.
  trip,

  /// A bag without its items.
  bag,

  /// One item, with its bag's id.
  item,
}

/// A record's id: its kind and the ids it is filed under, as
/// `item:<trip>/<bag>/<item>`. A bag or item's id names its trip, so
/// moving a bag to another trip deletes it from one and adds it to the
/// other.
class RecordId {
  const RecordId._(this.kind, this.parts);

  RecordId.trip(String tripId) : this._(RecordKind.trip, [tripId]);
  RecordId.bag(String tripId, String bagId) : this._(RecordKind.bag, [tripId, bagId]);
  RecordId.item(String tripId, String bagId, String itemId) : this._(RecordKind.item, [tripId, bagId, itemId]);

  final RecordKind kind;
  final List<String> parts;

  /// The trip the record belongs to.
  String get tripId => parts[0];

  /// The id in [text], or null when it isn't one, or isn't written as
  /// [toString] writes it.
  ///
  /// One spelling per record: `trip:%61` names the same trip as `trip:a`,
  /// and a record restored under the other spelling would be written to the
  /// trip but kept in the merge state under a name nothing reads back, so
  /// it would look deleted there and go into the next backup as a deletion.
  static RecordId? tryParse(String text) {
    final colon = text.indexOf(':');
    if (colon < 0) return null;
    final kind = RecordKind.values.where((k) => k.name == text.substring(0, colon)).firstOrNull;
    if (kind == null) return null;
    final List<String> parts;
    try {
      parts = [for (final part in text.substring(colon + 1).split('/')) Uri.decodeComponent(part)];
    } on ArgumentError {
      return null;
    } on FormatException {
      // Escapes that aren't UTF-8.
      return null;
    }
    final expected = switch (kind) {
      RecordKind.trip => 1,
      RecordKind.bag => 2,
      RecordKind.item => 3,
    };
    if (parts.length != expected || parts.any((part) => part.isEmpty)) return null;
    final id = RecordId._(kind, parts);
    return '$id' == text ? id : null;
  }

  @override
  String toString() => '${kind.name}:${parts.map(Uri.encodeComponent).join('/')}';

  @override
  bool operator ==(Object other) => other is RecordId && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;
}

/// One record as a backup holds it: its id, when it was written and by
/// which phone, and what it holds, or null once deleted.
class BackupRecord {
  const BackupRecord(this.id, this.ts, this.data);

  final String id;
  final Hlc ts;

  /// Null for a tombstone.
  final JsonMap? data;

  bool get deleted => data == null;

  /// The record in [json], or null when it isn't one.
  static BackupRecord? fromJson(Object? json) {
    final map = asMap(json);
    final id = asString(map?['id']);
    final ts = Hlc.tryParse(map?['ts']);
    if (map == null || id == null || ts == null || RecordId.tryParse(id) == null) return null;
    final data = map['data'];
    if (data != null && data is! Map) return null;
    return BackupRecord(id, ts, asMap(data));
  }

  JsonMap toJson() => {'id': id, 'ts': '$ts', 'data': ?data};

  @override
  String toString() => 'BackupRecord($id, $ts${deleted ? ', deleted' : ''})';
}

/// The most a record may hold, as JSON text. The biggest the app writes is
/// an item with the photo of its scan as a data URL, tens of kilobytes, or
/// a trip with a long packing list; this is far above both, and keeps a
/// doctored file from filling the phone.
const maxRecordLength = 1024 * 1024;

/// How deep a record's JSON may nest. The app's go a few levels down; far
/// deeper would overflow the stack of the code that reads or hashes it.
const maxRecordDepth = 32;

/// A photo id as the app makes them, with `generateId`: a UUID, which is
/// safe as a file name. An item's photo id is the name of the file its
/// photo is read from, deleted from and saved to, so one from a file must
/// not be able to name another file, as `../` would.
final _photoId = RegExp(r'^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$');

/// Whether [data], what a record under [id] holds, is something this phone
/// takes from a backup file: no longer than [maxRecordLength], no deeper
/// than [maxRecordDepth], and for an item, with a photo id the app could
/// have made. Everything the app writes is.
bool fitsRecord(RecordId id, JsonMap? data) {
  if (data == null) return true;
  if (!_nestsWithin(data, maxRecordDepth) || jsonEncode(data).length > maxRecordLength) return false;
  if (id.kind == RecordKind.item) {
    final photo = data['photoId'];
    if (photo != null && (photo is! String || !_photoId.hasMatch(photo))) return false;
  }
  return true;
}

/// Whether [value] nests no more than [depth] levels down.
bool _nestsWithin(Object? value, int depth) => switch (value) {
  final Map<Object?, Object?> map => depth > 0 && map.values.every((entry) => _nestsWithin(entry, depth - 1)),
  final List<Object?> list => depth > 0 && list.every((entry) => _nestsWithin(entry, depth - 1)),
  _ => true,
};

/// A short, stable fingerprint of [data]: the same map in any key order
/// gives the same one.
String fingerprint(Object? data) => base64Url.encode(sha256.convert(utf8.encode(canonicalJson(data))).bytes.sublist(0, 16));

/// [value] as JSON with every object's keys sorted.
String canonicalJson(Object? value) => jsonEncode(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = [for (final key in value.keys) key as String]..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return [for (final entry in value) _sorted(entry)];
  return value;
}

/// The records in the record store: trips and their bags in `trips_data`
/// and `luggages_data`, and the per-trip records.
///
/// Records are read and written as the raw JSON on disk, so fields this
/// version doesn't know about travel untouched.
class LocalRecords {
  LocalRecords(this._store);

  final RecordStore _store;

  /// Every record there is, by id, with what it holds.
  Map<String, JsonMap> read() {
    final out = <String, JsonMap>{};
    final packing = _perTrip(StorageKeys.packingLists);
    final customs = _perTrip(StorageKeys.customsChecklist);
    final returns = _perTrip(StorageKeys.returnChecks);
    final tripIds = <String>{};
    for (final trip in _list(StorageKeys.trips)) {
      final id = asText(trip['id']);
      if (id == null || !tripIds.add(id)) continue;
      out['${RecordId.trip(id)}'] = {'trip': trip, 'packing': ?packing[id], 'customs': ?customs[id], 'returns': ?returns[id]};
    }
    for (final bag in _list(StorageKeys.luggages)) {
      final id = asText(bag['id']);
      final tripId = asText(bag['tripId']);
      if (id == null || tripId == null) continue;
      out['${RecordId.bag(tripId, id)}'] = {
        for (final MapEntry(:key, :value) in bag.entries)
          if (key != 'products') key: value,
      };
      for (final entry in asList(bag['products'])) {
        final product = asMap(entry);
        final productId = asText(product?['id']);
        if (product == null || productId == null) continue;
        out['${RecordId.item(tripId, id, productId)}'] = product;
      }
    }
    return out;
  }

  /// Writes [changes], record id to what it now holds or null to delete it,
  /// in one synchronous step, so no save can slip in between. Returns the
  /// ids it could place: a bag whose trip isn't here, or an item whose bag
  /// isn't, is left out, as is a record that doesn't hold what its kind
  /// should. A deletion is always placed.
  Set<String> write(Map<String, JsonMap?> changes) {
    final ordered = [
      for (final MapEntry(:key, :value) in changes.entries)
        if (RecordId.tryParse(key) case final id?) (id: id, text: key, data: value),
    ]..sort((a, b) => a.id.kind.index.compareTo(b.id.kind.index));

    final trips = _list(StorageKeys.trips);
    final bags = _list(StorageKeys.luggages);
    final perTrip = {
      'packing': (key: StorageKeys.packingLists, map: _perTrip(StorageKeys.packingLists)),
      'customs': (key: StorageKeys.customsChecklist, map: _perTrip(StorageKeys.customsChecklist)),
      'returns': (key: StorageKeys.returnChecks, map: _perTrip(StorageKeys.returnChecks)),
    };
    final touched = <String>{};
    final placed = <String>{};
    final deletedTrips = <String>{};

    int bagIndex(String tripId, String bagId) => bags.indexWhere((bag) => bag['id'] == bagId && bag['tripId'] == tripId);

    for (final (:id, :text, :data) in ordered) {
      switch (id.kind) {
        case RecordKind.trip:
          final tripId = id.parts[0];
          final at = trips.indexWhere((trip) => trip['id'] == tripId);
          if (data == null) {
            if (at >= 0) trips.removeAt(at);
            deletedTrips.add(tripId);
            for (final entry in perTrip.values) {
              if (entry.map.remove(tripId) != null) touched.add(entry.key);
            }
          } else {
            final trip = asMap(data['trip']);
            if (trip == null) continue;
            final saved = {...trip, 'id': tripId};
            at >= 0 ? trips[at] = saved : trips.add(saved);
            for (final MapEntry(key: field, value: entry) in perTrip.entries) {
              final value = data[field];
              value == null ? entry.map.remove(tripId) : entry.map[tripId] = value;
              touched.add(entry.key);
            }
          }
          touched.add(StorageKeys.trips);
        case RecordKind.bag:
          final [tripId, bagId] = id.parts;
          final at = bagIndex(tripId, bagId);
          if (data == null) {
            if (at >= 0) bags.removeAt(at);
          } else {
            if (!trips.any((trip) => trip['id'] == tripId)) continue;
            final saved = {...data, 'id': bagId, 'tripId': tripId, 'products': at >= 0 ? bags[at]['products'] ?? const [] : const []};
            at >= 0 ? bags[at] = saved : bags.add(saved);
          }
          touched.add(StorageKeys.luggages);
        case RecordKind.item:
          final [tripId, bagId, itemId] = id.parts;
          final at = bagIndex(tripId, bagId);
          if (at < 0) {
            if (data == null) placed.add(text);
            continue;
          }
          final products = [for (final entry in asList(bags[at]['products'])) ?asMap(entry)];
          final index = products.indexWhere((product) => product['id'] == itemId);
          if (data == null) {
            if (index >= 0) products.removeAt(index);
          } else {
            final saved = {...data, 'id': itemId};
            index >= 0 ? products[index] = saved : products.add(saved);
          }
          bags[at] = {...bags[at], 'products': products};
          touched.add(StorageKeys.luggages);
      }
      placed.add(text);
    }

    // A deleted trip takes its bags with it, as deleting it here does.
    if (deletedTrips.isNotEmpty && bags.any((bag) => deletedTrips.contains(bag['tripId']))) {
      bags.removeWhere((bag) => deletedTrips.contains(bag['tripId']));
      touched.add(StorageKeys.luggages);
    }

    if (touched.contains(StorageKeys.trips)) _store.writeJson(StorageKeys.trips, trips);
    if (touched.contains(StorageKeys.luggages)) _store.writeJson(StorageKeys.luggages, bags);
    for (final entry in perTrip.values) {
      if (touched.contains(entry.key)) _store.writeJson(entry.key, entry.map);
    }
    return placed;
  }

  List<JsonMap> _list(String key) => [for (final entry in asList(_store.readJson(key))) ?asMap(entry)];

  Map<String, Object?> _perTrip(String key) => {...?asMap(_store.readJson(key))};
}
