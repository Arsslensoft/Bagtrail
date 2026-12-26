import 'package:collection/collection.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../utils/item_match.dart';
import 'templates.dart';
import 'types.dart';

class ItemStatus {
  const ItemStatus({required this.packed, required this.inBags, required this.bags});

  final bool packed;

  /// How many the trip's bags hold, up to the quantity on the list.
  final int inBags;

  /// Names of the bags holding it.
  final List<String> bags;
}

/// Each list item is packed once ticked by hand or once the trip's bags hold all of it.
List<ItemStatus> packingStatus(List<PackingItem> items, List<Luggage> luggages) {
  final found = matchItems([for (final item in items) Wanted(key: nameKey(item.name), quantity: item.quantity)], luggages).found;
  return [
    for (final (i, item) in items.indexed)
      ItemStatus(packed: (item.ticked ?? false) || found[i].count >= item.quantity, inBags: found[i].count, bags: found[i].bags),
  ];
}

/// Adds [quantity] of a list item to a bag, as an item without a barcode.
void putInBag(TripsRepository trips, Luggage luggage, String name, int quantity) {
  final code = itemCode(name);
  final existing = luggage.products.firstWhereOrNull((p) => p.barcode == code);
  if (existing != null) {
    trips.updateProductQuantity(luggage.id, existing.id, existing.quantity + quantity);
  } else {
    // The repository gives the item its id and when it was added.
    trips.addProduct(luggage.id, Product(id: '', barcode: code, name: name.trim(), quantity: quantity, addedAt: '', resolved: true));
  }
}

/// Other trips' packed items, each trip as a template, latest first: "pack like last time".
List<PackingTemplate> tripTemplates(List<Trip> trips, List<Luggage> luggages, String exceptTripId) {
  final others = trips.where((trip) => trip.id != exceptTripId).toList();
  mergeSort(others, compare: (a, b) => (b.departureAt ?? b.createdAt).compareTo(a.departureAt ?? a.createdAt));
  return [
    for (final trip in others)
      PackingTemplate(
        id: 'trip:${trip.id}',
        name: trip.name,
        items: [
          for (final item in tripItems(luggages.where((l) => l.tripId == trip.id).toList()))
            NewPackingItem(name: item.name, quantity: item.quantity, category: guessCategory(item.name)),
        ],
      ),
  ].where((template) => template.items.isNotEmpty).toList();
}
