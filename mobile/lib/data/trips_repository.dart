import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ids.dart';
import '../core/json.dart';
import '../core/providers.dart';
import '../core/storage/keys.dart';
import '../core/storage/record_store.dart';
import '../core/time.dart';
import '../models/luggage.dart';
import '../models/product.dart';
import '../models/trip.dart';

/// Thrown when a trip, bag or item that should exist does not.
class NotFoundError extends StateError {
  NotFoundError(super.message);
}

/// Thrown when an import file can't be read.
class ImportError extends FormatException {
  ImportError(super.message);
}

/// Trips and their bags, kept in the `trips_data` and `luggages_data`
/// records.
class TripsRepository {
  TripsRepository(this._store, {this.now = DateTime.now});

  final RecordStore _store;

  /// The clock, which tests fix.
  final DateTime Function() now;

  String _nowIso() => isoString(now());

  // ---------------------------------------------------------------------------
  // Trips
  // ---------------------------------------------------------------------------

  List<Trip> trips() => [
    for (final entry in asList(_store.readJson(StorageKeys.trips)))
      if (asMap(entry) case final json?) Trip.fromJson(json),
  ];

  void saveTrips(List<Trip> trips) => _store.writeJson(StorageKeys.trips, [for (final trip in trips) trip.toJson()]);

  Trip? tripById(String id) => trips().firstWhereOrNull((trip) => trip.id == id);

  Trip createTrip({
    required String name,
    required String color,
    String? description,
    TripDirection? direction,
    String? flightNumber,
    String? fromAirportCode,
    String? toAirportCode,
    String? departureAt,
    String? arrivalAt,
    String? estimatedDepartureAt,
    String? departureZone,
    String? arrivalZone,
    String? gate,
    String? terminal,
    String? outboundTripId,
  }) {
    final now = _nowIso();
    final trip = Trip(
      id: generateId(),
      name: name,
      description: description,
      color: color,
      direction: direction,
      flightNumber: flightNumber,
      fromAirportCode: fromAirportCode,
      toAirportCode: toAirportCode,
      departureAt: departureAt,
      arrivalAt: arrivalAt,
      estimatedDepartureAt: estimatedDepartureAt,
      departureZone: departureZone,
      arrivalZone: arrivalZone,
      gate: gate,
      terminal: terminal,
      outboundTripId: outboundTripId,
      createdAt: now,
      updatedAt: now,
    );
    saveTrips([...trips(), trip]);
    return trip;
  }

  /// Applies [change] to the trip and stamps it updated.
  Trip updateTrip(String id, Trip Function(Trip trip) change) {
    final all = trips();
    final index = all.indexWhere((trip) => trip.id == id);
    if (index == -1) throw NotFoundError('Trip $id not found');
    final updated = change(all[index]).copyWith(id: id, createdAt: all[index].createdAt, updatedAt: _nowIso());
    all[index] = updated;
    saveTrips(all);
    return updated;
  }

  /// Deletes the trip and every bag in it.
  void deleteTrip(String id) {
    saveLuggages(luggages().where((luggage) => luggage.tripId != id).toList());
    saveTrips(trips().where((trip) => trip.id != id).toList());
  }

  /// The trip and its bags as a `lo-trip` file, to share ([exportedLuggage]).
  JsonMap exportTrip(String tripId) {
    final trip = tripById(tripId);
    if (trip == null) throw NotFoundError('Trip $tripId not found');
    return {
      'app': 'lo-trip',
      'v': 1,
      'exportedAt': _nowIso(),
      'trip': trip.toJson()..removeWhere((key, _) => trip.extra.containsKey(key)),
      'luggages': [for (final luggage in luggagesByTrip(tripId)) exportedLuggage(luggage)],
    };
  }

  /// The bag as a `lo-bag` file, to share ([exportedLuggage]).
  JsonMap exportLuggage(String luggageId) {
    final luggage = luggageById(luggageId);
    if (luggage == null) throw NotFoundError('Luggage $luggageId not found');
    return {'app': 'lo-bag', 'v': 1, 'exportedAt': _nowIso(), 'luggage': exportedLuggage(luggage)};
  }

  /// A bag as an export file holds it. These files are made to be shared,
  /// through the share sheet, and are read back as a new copy
  /// ([importTrip]), not as a backup: that is the backup file's job. So
  /// they leave out what the copy never reads and only this phone should
  /// hold: the boarding pass, whose barcode names the traveller and their
  /// booking; the item photos and the frames barcodes were read in; and
  /// fields a newer version wrote that this one doesn't know.
  static JsonMap exportedLuggage(Luggage luggage) {
    final products = [
      for (final product in luggage.products)
        product.copyWith(photoId: null, imageUrl: null).toJson()..removeWhere((key, _) => product.extra.containsKey(key)),
    ];
    return luggage.copyWith(boardingPass: null).toJson()
      ..removeWhere((key, _) => luggage.extra.containsKey(key))
      ..['products'] = products;
  }

  /// Adds the trip and bags from a `lo-trip` file, with new ids, and returns the new trip.
  Trip importTrip(Object? payload) {
    final file = asMap(payload);
    if (file == null) throw ImportError('Invalid import file');
    if (file['app'] != 'lo-trip' || file['v'] != 1) throw ImportError('Unsupported import file format');

    final tripRaw = asMap(file['trip']);
    final luggagesRaw = file['luggages'];
    if (tripRaw == null || luggagesRaw is! List) throw ImportError('Import file is missing trip data');

    final tripName = asString(tripRaw['name'])?.trim() ?? '';
    if (tripName.isEmpty) throw ImportError('Trip name is required in import file');

    final now = _nowIso();
    final trip = Trip(
      id: generateId(),
      name: tripName,
      description: asString(tripRaw['description']),
      color: asString(tripRaw['color']) ?? luggageColors[0].hex,
      direction: TripDirection.fromJson(tripRaw['direction']),
      flightNumber: asString(tripRaw['flightNumber']),
      fromAirportCode: asString(tripRaw['fromAirportCode']),
      toAirportCode: asString(tripRaw['toAirportCode']),
      departureAt: asString(tripRaw['departureAt']),
      arrivalAt: asString(tripRaw['arrivalAt']),
      estimatedDepartureAt: asString(tripRaw['estimatedDepartureAt']),
      departureZone: asString(tripRaw['departureZone']),
      arrivalZone: asString(tripRaw['arrivalZone']),
      gate: asString(tripRaw['gate']),
      terminal: asString(tripRaw['terminal']),
      createdAt: now,
      updatedAt: now,
    );

    final imported = <Luggage>[];
    for (final entry in luggagesRaw) {
      final bag = asMap(entry);
      if (bag == null) continue;
      final bagNow = _nowIso();
      final products = <Product>[];
      for (final raw in asList(bag['products'])) {
        final product = asMap(raw);
        if (product == null) continue;
        final barcode = asString(product['barcode']) ?? '';
        if (barcode.isEmpty) continue;
        final quantity = asNum(product['quantity']);
        products.add(
          Product(
            id: generateId(),
            barcode: barcode,
            name: asString(product['name']) ?? 'Unknown item',
            brand: asString(product['brand']),
            description: asString(product['description']),
            resolved: asBool(product['resolved']),
            quantity: quantity != null && quantity > 0 ? quantity.floor() : 1,
            addedAt: asString(product['addedAt']) ?? bagNow,
            updatedAt: bagNow,
            value: asAmount(product['value']),
            currency: asString(product['currency']),
            purchasedAt: asString(product['purchasedAt']),
            boughtOnTrip: product['boughtOnTrip'] == true ? true : null,
            weightGrams: asAmount(product['weightGrams']),
            volumeMl: asAmount(product['volumeMl']),
            netContent: asString(product['netContent']),
            // Pictures stay on the phone they were taken on.
          ),
        );
      }
      final name = asString(bag['name']);
      imported.add(
        Luggage(
          id: generateId(),
          tripId: trip.id,
          name: name != null && name.trim().isNotEmpty ? name : 'Imported bag',
          description: asString(bag['description']),
          color: asString(bag['color']) ?? trip.color,
          createdAt: bagNow,
          updatedAt: bagNow,
          products: products,
          baggageTag: asString(bag['baggageTag']),
          kind: LuggageKind.fromJson(bag['kind']),
          emptyWeightKg: asAmount(bag['emptyWeightKg']),
          allowanceKg: asAmount(bag['allowanceKg']),
        ),
      );
    }

    saveTrips([...trips(), trip]);
    saveLuggages([...luggages(), ...imported]);
    return trip;
  }

  /// Parses and imports the text of a `lo-trip` file.
  Trip importTripText(String text) {
    final Object? payload;
    try {
      payload = jsonDecode(text);
    } on FormatException {
      throw ImportError('Invalid import file');
    }
    return importTrip(payload);
  }

  // ---------------------------------------------------------------------------
  // Bags
  // ---------------------------------------------------------------------------

  List<Luggage> luggages() => [
    for (final entry in asList(_store.readJson(StorageKeys.luggages)))
      if (asMap(entry) case final json?) Luggage.fromJson(json),
  ];

  /// Every bag, as [luggages], or null when the bags' record is there but
  /// couldn't be read, decrypted or decoded as a list: [luggages] then says
  /// there are none, though they are still on disk, so nothing may be
  /// taken for gone because of it, as the start-up sweeps would take every
  /// item photo and claim receipt. Never set reads as no bags.
  List<Luggage>? readableLuggages() {
    if (_store.isUnreadable(StorageKeys.luggages)) return null;
    if (_store.get(StorageKeys.luggages) == null) return const [];
    if (_store.readJson(StorageKeys.luggages) is! List) return null;
    return luggages();
  }

  List<Luggage> luggagesByTrip(String tripId) => luggages().where((luggage) => luggage.tripId == tripId).toList();

  void saveLuggages(List<Luggage> luggages) => _store.writeJson(StorageKeys.luggages, [for (final luggage in luggages) luggage.toJson()]);

  Luggage? luggageById(String id) => luggages().firstWhereOrNull((luggage) => luggage.id == id);

  Luggage createLuggage({
    required String tripId,
    required String name,
    required String color,
    String? description,
    String? baggageTag,
    String? boardingPass,
    LuggageKind? kind,
    double? emptyWeightKg,
    double? allowanceKg,
  }) {
    final now = _nowIso();
    final luggage = Luggage(
      id: generateId(),
      tripId: tripId,
      name: name,
      description: description,
      color: color,
      createdAt: now,
      updatedAt: now,
      baggageTag: baggageTag,
      boardingPass: boardingPass,
      kind: kind,
      emptyWeightKg: emptyWeightKg,
      allowanceKg: allowanceKg,
    );
    saveLuggages([...luggages(), luggage]);
    return luggage;
  }

  /// Applies [change] to the bag and stamps it updated.
  Luggage updateLuggage(String id, Luggage Function(Luggage luggage) change) {
    final all = luggages();
    final index = all.indexWhere((luggage) => luggage.id == id);
    if (index == -1) throw NotFoundError('Luggage $id not found');
    final updated = change(all[index]).copyWith(id: id, createdAt: all[index].createdAt, updatedAt: _nowIso());
    all[index] = updated;
    saveLuggages(all);
    return updated;
  }

  void deleteLuggage(String id) => saveLuggages(luggages().where((luggage) => luggage.id != id).toList());

  /// Puts back a bag removed with [deleteLuggage], where it was, for undo.
  void restoreLuggage(Luggage luggage, {int? index}) {
    final all = luggages().where((other) => other.id != luggage.id).toList();
    all.insert((index ?? all.length).clamp(0, all.length), luggage);
    saveLuggages(all);
  }

  /// Adds [product] to the bag, or counts one more of an item with the same
  /// barcode. With [addQuantity], such an item counts all of [product]'s
  /// quantity more instead, for items brought in from another bag.
  Product addProduct(String luggageId, Product product, {bool addQuantity = false}) {
    late Product added;
    final now = _nowIso();
    _updateProducts(luggageId, (products) {
      final existing = products.indexWhere((p) => p.barcode == product.barcode);
      if (existing != -1) {
        final current = products[existing];
        added = current.copyWith(
          quantity: current.quantity + (addQuantity ? product.quantity : 1),
          // Keep the first available photo if the existing record doesn't have one.
          imageUrl: current.imageUrl ?? product.imageUrl,
          photoId: current.photoId ?? product.photoId,
          updatedAt: now,
        );
        products[existing] = added;
      } else {
        added = product.copyWith(id: generateId(), addedAt: now, updatedAt: now);
        products.add(added);
      }
    });
    return added;
  }

  void removeProduct(String luggageId, String productId) =>
      _updateProducts(luggageId, (products) => products.removeWhere((p) => p.id == productId));

  /// Puts back an item removed with [removeProduct], where it was and under
  /// its old id, for undo. It is stamped as changed now, so the put back
  /// item is newer than its removal in any backup that has it.
  void restoreProduct(String luggageId, Product product, {int? index}) => _updateProducts(luggageId, (products) {
    products.removeWhere((p) => p.id == product.id);
    products.insert((index ?? products.length).clamp(0, products.length), product.copyWith(updatedAt: _nowIso()));
  });

  /// Sets how many of the item are packed; zero or less removes it.
  void updateProductQuantity(String luggageId, String productId, int quantity) => _updateProducts(luggageId, (products) {
    final index = products.indexWhere((p) => p.id == productId);
    if (index == -1) throw NotFoundError('Product $productId not found');
    if (quantity <= 0) {
      products.removeAt(index);
    } else {
      products[index] = products[index].copyWith(quantity: quantity, updatedAt: _nowIso());
    }
  });

  /// Applies [change] to the item and stamps it updated. Its id, barcode and when it was added stay.
  Product updateProduct(String luggageId, String productId, Product Function(Product product) change) {
    late Product updated;
    _updateProducts(luggageId, (products) {
      final index = products.indexWhere((p) => p.id == productId);
      if (index == -1) throw NotFoundError('Product $productId not found');
      final current = products[index];
      updated = change(current).copyWith(id: current.id, barcode: current.barcode, addedAt: current.addedAt, updatedAt: _nowIso());
      products[index] = updated;
    });
    return updated;
  }

  void _updateProducts(String luggageId, void Function(List<Product> products) change) {
    final all = luggages();
    final index = all.indexWhere((luggage) => luggage.id == luggageId);
    if (index == -1) throw NotFoundError('Luggage $luggageId not found');
    final products = [...all[index].products];
    change(products);
    all[index] = all[index].copyWith(products: products, updatedAt: _nowIso());
    saveLuggages(all);
  }
}

final tripsRepositoryProvider = Provider<TripsRepository>(
  (ref) => TripsRepository(ref.watch(recordStoreProvider), now: ref.watch(clockProvider)),
);

/// Every trip, in the order they were made.
final tripsProvider = Provider<List<Trip>>((ref) {
  watchRecords(ref, [StorageKeys.trips]);
  return ref.watch(tripsRepositoryProvider).trips();
});

/// Every bag, in every trip.
final luggagesProvider = Provider<List<Luggage>>((ref) {
  watchRecords(ref, [StorageKeys.luggages]);
  return ref.watch(tripsRepositoryProvider).luggages();
});

final tripProvider = Provider.family<Trip?, String>(
  (ref, tripId) => ref.watch(tripsProvider).firstWhereOrNull((trip) => trip.id == tripId),
);

/// The bags in one trip.
final tripLuggagesProvider = Provider.family<List<Luggage>, String>(
  (ref, tripId) => ref.watch(luggagesProvider).where((luggage) => luggage.tripId == tripId).toList(),
);

final luggageProvider = Provider.family<Luggage?, String>(
  (ref, luggageId) => ref.watch(luggagesProvider).firstWhereOrNull((luggage) => luggage.id == luggageId),
);
