import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/json.dart';
import '../core/providers.dart';
import '../core/storage/keys.dart';
import '../core/storage/record_store.dart';

/// Whether [code] is shaped like a product's barcode: the digits of an
/// EAN-8, a UPC-A, an EAN-13 or a GTIN-14, however it was printed, a shop's
/// Code 128 label included. The camera also reads boarding passes, links
/// and notes, which are no product's.
bool isProductBarcode(String code) => RegExp(r'^(\d{8}|\d{12,14})$').hasMatch(code);

/// One spelling for a barcode that scanners give in several: a UPC-A is an
/// EAN-13 without its leading 0, and a GTIN-14 of a single item one with a
/// 0 more.
String _canonical(String code) => switch (code.length) {
  12 => '0$code',
  14 when code.startsWith('0') => code.substring(1),
  _ => code,
};

/// What the app knows about a barcode.
class KnownProduct {
  const KnownProduct({required this.name, this.brand, this.netContent, this.fromList = true});

  final String name;
  final String? brand;

  /// Pack size as printed, e.g. "250 ml".
  final String? netContent;

  /// False when only the traveller's own name for it is known.
  final bool fromList;

  @override
  bool operator ==(Object other) =>
      other is KnownProduct && other.name == name && other.brand == brand && other.netContent == netContent && other.fromList == fromList;

  @override
  int get hashCode => Object.hash(name, brand, netContent, fromList);

  @override
  String toString() => 'KnownProduct($name, brand: $brand, netContent: $netContent, fromList: $fromList)';
}

/// The products shipped with the app, as `tool/barcodes.py` wrote them from
/// Open Food Facts and Open Beauty Facts: `code|name|brand|quantity` lines
/// in the order of their codes. Searched as it is, since reading all its
/// lines into a map would take several times its 3 MB.
class ProductList {
  ProductList(this._bytes);

  final Uint8List _bytes;

  static const _newline = 0x0A;

  KnownProduct? operator [](String barcode) {
    final wanted = ascii.encode('${_canonical(barcode)}|');
    var low = 0;
    var high = _bytes.length;
    while (low < high) {
      // The line around the middle of what is left.
      final middle = (low + high) ~/ 2;
      var start = middle;
      while (start > low && _bytes[start - 1] != _newline) {
        start--;
      }
      var end = middle;
      while (end < high && _bytes[end] != _newline) {
        end++;
      }
      final order = _compare(wanted, start, end);
      if (order == 0) return _read(utf8.decode(Uint8List.sublistView(_bytes, start, end)));
      if (order < 0) {
        high = start;
      } else {
        low = end + 1;
      }
    }
    return null;
  }

  int _compare(Uint8List wanted, int start, int end) {
    for (var i = 0; i < wanted.length; i++) {
      if (start + i >= end) return 1;
      final difference = wanted[i] - _bytes[start + i];
      if (difference != 0) return difference;
    }
    return 0;
  }

  static KnownProduct? _read(String line) => switch (line.split('|')) {
    [_, final name, final brand, final quantity] => KnownProduct(
      name: name,
      brand: brand.isEmpty ? null : brand,
      netContent: quantity.isEmpty ? null : quantity,
    ),
    _ => null,
  };
}

/// The names the traveller gave to products, by barcode, so that naming one
/// once is enough.
class ProductNames {
  const ProductNames(this._store);

  final RecordStore _store;

  JsonMap get _names => asMap(_store.readJson(StorageKeys.productNames)) ?? const {};

  String? operator [](String barcode) => asText(_names[_canonical(barcode)]);

  /// Remembers [name] for [barcode], unless that isn't a product's.
  void remember(String barcode, String name) {
    final trimmed = name.trim();
    if (!isProductBarcode(barcode) || trimmed.isEmpty || trimmed == barcode || this[barcode] == trimmed) return;
    _store.writeJson(StorageKeys.productNames, {..._names, _canonical(barcode): trimmed});
  }
}

final productNamesProvider = Provider<ProductNames>((ref) => ProductNames(ref.watch(recordStoreProvider)));

/// The product list, read once when first needed.
final productListProvider = FutureProvider<ProductList>(
  (ref) async => ProductList(Uint8List.sublistView(await rootBundle.load('assets/barcodes.txt'))),
);

/// Finds a barcode's product: by the name the traveller gave it, then in the
/// list shipped with the app. Null when neither knows it.
class ProductLookup {
  const ProductLookup({required this.names, required this.list});

  final ProductNames names;
  final Future<ProductList> Function() list;

  Future<KnownProduct?> find(String barcode) async {
    if (!isProductBarcode(barcode)) return null;
    final listed = (await list())[barcode];
    final name = names[barcode];
    if (name == null) return listed;
    return KnownProduct(name: name, brand: listed?.brand, netContent: listed?.netContent, fromList: listed != null);
  }
}

final productLookupProvider = Provider<ProductLookup>(
  (ref) => ProductLookup(names: ref.watch(productNamesProvider), list: () => ref.read(productListProvider.future)),
);
