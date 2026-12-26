import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/utils/product_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

ProductList _listOf(List<String> lines) => ProductList(utf8.encode('${lines.join('\n')}\n'));

void main() {
  group('isProductBarcode', () {
    test('holds for the digits of a product, and nothing else a camera reads', () {
      for (final code in ['96385074', '036000291452', '3017620422003', '13017620422000']) {
        expect(isProductBarcode(code), isTrue, reason: code);
      }
      for (final code in ['', '123', '1234567890', 'SKU-4471', 'https://example.test/3017620422003', 'M1DUPONT/JEAN']) {
        expect(isProductBarcode(code), isFalse, reason: code);
      }
    });
  });

  group('ProductList', () {
    test('finds every product, first and last included, and no other', () {
      for (final count in [1, 2, 3, 10, 57]) {
        final codes = [for (var i = 0; i < count; i++) '${2000000000000 + i * 2}'];
        final list = _listOf([for (final code in codes) '$code|Product $code||']);
        for (final code in codes) {
          expect(list[code]?.name, 'Product $code', reason: '$code of $count');
          expect(list['${int.parse(code) + 1}'], isNull);
        }
        expect(list['1000000000000'], isNull);
        expect(list['9999999999999'], isNull);
      }
    });

    test('reads names in any script, and leaves out what is blank', () {
      final list = _listOf(['3017620422003|Pâte à tartiner|Ferrero|400 g', '6194000000000|شاي أخضر||']);

      expect(list['3017620422003'], const KnownProduct(name: 'Pâte à tartiner', brand: 'Ferrero', netContent: '400 g'));
      expect(list['6194000000000'], const KnownProduct(name: 'شاي أخضر'));
    });

    test('knows a code by each spelling scanners give it', () {
      final list = _listOf(['0036000291452|Tissues||']);

      expect(list['036000291452']?.name, 'Tissues');
      expect(list['0036000291452']?.name, 'Tissues');
      expect(list['00036000291452']?.name, 'Tissues');
    });

    test('is empty without products', () => expect(ProductList(Uint8List(0))['3017620422003'], isNull));

    test('finds products in the list shipped with the app, which is in order', () {
      final bytes = File('assets/barcodes.txt').readAsBytesSync();
      final list = ProductList(bytes);
      final lines = const LineSplitter().convert(utf8.decode(bytes));

      expect(lines.length, greaterThan(50000));
      expect(list['3017620422003'], isA<KnownProduct>().having((p) => (p.name, p.brand), 'name and brand', ('Nutella', 'Ferrero')));
      for (var i = 0; i < lines.length; i += 97) {
        final [code, name, _, _] = lines[i].split('|');
        expect(isProductBarcode(code), isTrue, reason: lines[i]);
        expect(list[code]?.name, name, reason: lines[i]);
      }
    });
  });

  group('ProductLookup', () {
    late RecordStore store;
    late ProductNames names;
    late ProductLookup lookup;

    setUp(() {
      store = RecordStore.memory();
      names = ProductNames(store);
      lookup = ProductLookup(names: names, list: () async => _listOf(['3017620422003|Nutella|Ferrero|400 g']));
    });

    test('takes the name the traveller gave before the one in the list, and keeps the rest', () async {
      expect((await lookup.find('3017620422003'))?.name, 'Nutella');

      names.remember('3017620422003', ' Hazelnut spread ');

      expect(await lookup.find('3017620422003'), const KnownProduct(name: 'Hazelnut spread', brand: 'Ferrero', netContent: '400 g'));
    });

    test('finds a product only the traveller named, once and for all', () async {
      expect(await lookup.find('6191234567890'), isNull);

      names.remember('6191234567890', 'Harissa');

      final reopened = ProductLookup(names: ProductNames(store), list: () async => _listOf(const []));
      expect(await reopened.find('6191234567890'), const KnownProduct(name: 'Harissa', fromList: false));
    });

    test('does not read the list for a code that is no product’s', () async {
      final strict = ProductLookup(names: names, list: () => fail('read the list'));

      expect(await strict.find('SKU-4471'), isNull);
    });

    test('remembers no blank name, no barcode as a name, and nothing for other codes', () {
      names
        ..remember('3017620422003', '  ')
        ..remember('3017620422003', '3017620422003')
        ..remember('item:socks', 'Socks');

      expect(store.get(StorageKeys.productNames), isNull);
    });
  });
}
