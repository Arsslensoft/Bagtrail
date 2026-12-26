import 'package:bagtrail/utils/item_match.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

void main() {
  group('nameKey', () {
    test('ignores case, accents, punctuation and a plural "s"', () {
      expect(nameKey('T-Shirts'), nameKey('t shirt'));
      expect(nameKey('  Crème  solaire! '), 'creme solaire');
      expect(nameKey('Socks'), nameKey('sock'));
    });

    test('keeps short words and double "s" as they are', () {
      expect(nameKey('Bus pass'), 'bus pass');
      expect(nameKey('Dress'), 'dress');
    });

    test('keeps letters from other scripts', () {
      expect(nameKey('歯ブラシ'), isNot(''));
      expect(nameKey('歯ブラシ'), isNot(nameKey('充電器')));
    });
  });

  group('tripItems', () {
    test('counts one entry per barcode or name across bags', () {
      final items = tripItems([
        makeLuggage(
          name: 'Carry-on',
          products: [
            makeProduct(id: 'a', barcode: '111', name: 'Nivea sun cream 200ml'),
            makeProduct(id: 'b', barcode: 'item:socks', name: 'Socks', quantity: 3),
          ],
        ),
        makeLuggage(
          id: 'bag-2',
          name: 'Suitcase',
          products: [
            makeProduct(id: 'c', barcode: '111', name: 'Sun cream'),
            makeProduct(id: 'd', barcode: 'item:sock', name: 'sock', quantity: 2),
          ],
        ),
      ]);

      expect(items.map((i) => [i.key, i.name, i.quantity, i.barcodes, i.bags]), [
        [
          'nivea sun cream 200ml',
          'Nivea sun cream 200ml',
          2,
          ['111'],
          ['Carry-on', 'Suitcase'],
        ],
        [
          'sock',
          'Socks',
          5,
          <String>[],
          ['Carry-on', 'Suitcase'],
        ],
      ]);
    });
  });

  group('matchItems', () {
    test('matches on barcode first, then on name, and counts each product once', () {
      final bag = makeLuggage(
        name: 'Back home',
        products: [
          makeProduct(id: 'renamed', barcode: '111', name: 'Sunscreen'),
          makeProduct(id: 'socks', barcode: 'item:socks', name: 'Socks', quantity: 3),
          makeProduct(id: 'gift', barcode: '222', name: 'Port wine'),
        ],
      );

      final result = matchItems(
        [
          Wanted(key: nameKey('Nivea sun cream'), quantity: 1, barcodes: ['111']),
          const Wanted(key: 'sock', quantity: 2),
          const Wanted(key: 'sock', quantity: 2),
        ],
        [bag],
      );

      expect(result.found.map((f) => [f.count, f.bags]), [
        [
          1,
          ['Back home'],
        ],
        [
          2,
          ['Back home'],
        ],
        [
          1,
          ['Back home'],
        ],
      ]);
      expect(result.unmatched, [(luggage: bag, productId: 'gift')]);
    });

    test('never matches an empty name', () {
      final result = matchItems(
        [const Wanted(key: '', quantity: 1)],
        [
          makeLuggage(products: [makeProduct(name: '!!!')]),
        ],
      );
      expect(result.found[0].count, 0);
    });
  });
}
