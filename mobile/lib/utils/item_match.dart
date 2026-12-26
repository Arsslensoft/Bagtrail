import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../models/luggage.dart';

final _marks = RegExp(r'\p{M}', unicode: true);
final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// A name reduced to what matters for matching: lower case, no accents or
/// punctuation, and no plural "s", so "T-Shirts" matches "t shirt".
String nameKey(String name) => unorm
    .nfd(name)
    .replaceAll(_marks, '')
    .toLowerCase()
    .replaceAll(_notLetterOrDigit, ' ')
    .trim()
    .split(' ')
    .map((word) => word.length > 3 && word.endsWith('s') && !word.endsWith('ss') ? word.substring(0, word.length - 1) : word)
    .join(' ');

/// One kind of item across a trip's bags.
class TripItem {
  TripItem({required this.key, required this.name});

  /// [nameKey] of the first name seen; what marks on the item are kept under.
  final String key;
  final String name;
  int quantity = 0;

  /// Real barcodes, so a renamed product still matches.
  final List<String> barcodes = [];

  /// Names of the bags it is in.
  final List<String> bags = [];
}

/// The items in a trip's bags, one entry per kind: same barcode or same name.
List<TripItem> tripItems(List<Luggage> luggages) {
  final items = <TripItem>[];
  final byName = <String, TripItem>{};
  final byBarcode = <String, TripItem>{};
  for (final bag in luggages) {
    for (final product in bag.products) {
      final key = nameKey(product.name);
      final barcode = product.hasBarcode ? product.barcode : null;
      var item = (barcode != null ? byBarcode[barcode] : null) ?? byName[key];
      if (item == null) {
        item = TripItem(key: key, name: product.name.trim());
        items.add(item);
        byName[key] = item;
      }
      item.quantity += product.quantity;
      if (barcode != null && !item.barcodes.contains(barcode)) {
        item.barcodes.add(barcode);
        byBarcode[barcode] = item;
      }
      if (!item.bags.contains(bag.name)) item.bags.add(bag.name);
    }
  }
  return items;
}

/// An item a list asks for.
class Wanted {
  const Wanted({required this.key, required this.quantity, this.barcodes});

  final String key;
  final int quantity;
  final List<String>? barcodes;
}

/// How much of a wanted item the bags hold.
class Found {
  Found();

  /// How many the bags hold, up to the quantity wanted.
  int count = 0;

  /// Names of the bags they are in.
  final List<String> bags = [];
}

class MatchResult {
  const MatchResult(this.found, this.unmatched);

  /// One entry per wanted item, in the same order.
  final List<Found> found;

  /// Products no wanted item took any of.
  final List<({Luggage luggage, String productId})> unmatched;
}

class _Entry {
  _Entry(this.luggage, this.productId, this.barcode, this.key, this.quantity) : left = quantity;

  final Luggage luggage;
  final String productId;
  final String barcode;
  final String key;
  final int quantity;
  int left;
}

/// Finds each wanted item in the bags: by barcode first, then by name. A
/// product counts towards one wanted item only, so two lists asking for
/// socks can't both claim the same pair.
MatchResult matchItems(List<Wanted> wanted, List<Luggage> luggages) {
  final pool = [
    for (final luggage in luggages)
      for (final product in luggage.products) _Entry(luggage, product.id, product.barcode, nameKey(product.name), product.quantity),
  ];
  final found = [for (final _ in wanted) Found()];

  void take(int i, bool Function(_Entry entry) fits) {
    for (final entry in pool) {
      final need = wanted[i].quantity - found[i].count;
      if (need <= 0) return;
      if (entry.left == 0 || !fits(entry)) continue;
      final n = need < entry.left ? need : entry.left;
      entry.left -= n;
      found[i].count += n;
      if (!found[i].bags.contains(entry.luggage.name)) found[i].bags.add(entry.luggage.name);
    }
  }

  for (final (i, w) in wanted.indexed) {
    take(i, (e) => w.barcodes?.contains(e.barcode) ?? false);
  }
  for (final (i, w) in wanted.indexed) {
    take(i, (e) => w.key.isNotEmpty && e.key == w.key);
  }

  return MatchResult(found, [
    for (final e in pool)
      if (e.left == e.quantity) (luggage: e.luggage, productId: e.productId),
  ]);
}
