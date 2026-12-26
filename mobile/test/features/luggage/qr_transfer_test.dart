import 'dart:convert';
import 'dart:math';

import 'package:bagtrail/features/luggage/qr_transfer.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

int _bytes(String s) => utf8.encode(s).length;

Product _product({
  String id = 'product-1',
  required String barcode,
  required String name,
  String? brand,
  int quantity = 1,
  String? imageUrl,
  bool? resolved,
  String? description,
}) => makeProduct(
  id: id,
  barcode: barcode,
  name: name,
  quantity: quantity,
  change: (p) => p.copyWith(brand: brand, imageUrl: imageUrl, resolved: resolved, description: description),
);

void main() {
  group('encodeLuggagePayload / decodeLuggagePayload', () {
    final bag = makeLuggage(
      id: 'bag-1',
      name: 'Carry-on',
      products: [
        _product(
          barcode: '3017620422003',
          name: 'Nutella',
          brand: 'Ferrero',
          quantity: 2,
          imageUrl: 'https://img/n.jpg',
          resolved: true,
          description: 'Spread',
        ),
        _product(barcode: '999', name: '999', resolved: false, description: 'Barcode: 999'),
      ],
    );

    test('round-trips a bag as compact product rows', () {
      final decoded = decodeLuggagePayload(encodeLuggagePayload(bag));

      // JSON has no `undefined`, so optional columns come back as null.
      expect(decoded?.toJson(), {
        'app': 'lo',
        'v': 1,
        'id': 'bag-1',
        'name': 'Carry-on',
        'p': [
          ['3017620422003', 'Nutella', 'Ferrero', 2, null, null],
          ['999', '999', null, 1, 1, 'Barcode: 999'],
        ],
      });
    });

    test('writes the same text in every version, without the picture', () {
      expect(
        encodeLuggagePayload(bag),
        '{"app":"lo","v":1,"id":"bag-1","name":"Carry-on","p":[["3017620422003","Nutella","Ferrero",2,null,null],'
        '["999","999",null,1,1,"Barcode: 999"]]}',
      );
    });

    test('reads a part of a multi-part code', () {
      final part = decodeLuggagePayload(
        '{"app":"lo","v":1,"id":"big","name":"Big bag","p":[["1","One",null,3,null,null]],"sid":"0a1b2c3d4e5f","part":2,"total":3}',
      );

      expect([part?.isMultiPart, part?.sid, part?.part, part?.total], [true, '0a1b2c3d4e5f', 2, 3]);
      expect(part?.rows.single, const LuggageQRRow(barcode: '1', name: 'One', quantity: 3));
    });

    for (final (label, raw) in [
      ('a product barcode', '3017620422003'),
      ('plain text', 'hello world'),
      ('JSON null', 'null'),
      ('a trip export', jsonEncode({'app': 'lo-trip', 'v': 1, 'trip': <String, Object?>{}, 'luggages': <Object?>[]})),
      ('a newer version', jsonEncode({'app': 'lo', 'v': 2, 'p': <Object?>[]})),
      ('a payload without products', jsonEncode({'app': 'lo', 'v': 1, 'id': 'x', 'name': 'x'})),
    ]) {
      test('ignores $label', () => expect(decodeLuggagePayload(raw), isNull));
    }
  });

  group('getQRPayloads', () {
    List<Product> productsFor(int count) => [
      for (var i = 0; i < count; i++)
        _product(
          id: 'p$i',
          barcode: '${1000000000000 + i}',
          name: 'Product number $i with a reasonably descriptive name',
          brand: 'Some Brand',
          imageUrl: 'https://images.openfoodfacts.org/images/products/$i/front_en.400.jpg',
        ),
    ];

    test('uses one QR code when everything fits', () {
      final bag = makeLuggage(products: productsFor(3));

      expect(getQRPayloads(bag), [encodeLuggagePayload(bag)]);
    });

    test('splits a large bag into numbered parts that each fit in a QR code', () {
      final bag = makeLuggage(id: 'big', name: 'Big bag', products: productsFor(60));

      final parts = [
        for (final raw in getQRPayloads(bag, random: Random(1)))
          if (_bytes(raw) <= qrMaxBytes) decodeLuggagePayload(raw)! else fail('A part is ${_bytes(raw)} bytes'),
      ];

      expect(parts.length, greaterThan(1));
      expect({for (final p in parts) p.sid}, hasLength(1));
      expect(parts.first.sid, matches(RegExp(r'^[0-9a-f]{12}$')));
      expect([for (final p in parts) p.part], [for (var i = 1; i <= parts.length; i++) i]);
      expect(parts.every((p) => p.total == parts.length && p.id == 'big' && p.name == 'Big bag'), isTrue);
      expect([for (final p in parts) ...p.rows.map((row) => row.barcode)], [for (final p in bag.products) p.barcode]);
    });

    test('drops a description only when the product would not fit otherwise', () {
      final bag = makeLuggage(
        products: [
          _product(barcode: 'desc', name: 'Huge', resolved: false, description: 'x' * 4000),
          _product(barcode: 'small', name: 'Small', resolved: false, description: 'A jar'),
        ],
      );

      final rows = [
        for (final raw in getQRPayloads(bag))
          if (_bytes(raw) <= qrMaxBytes) ...decodeLuggagePayload(raw)!.rows.map((row) => row.toJson()) else fail('Too large'),
      ];

      expect(rows, [
        ['desc', 'Huge', null, 1, 1, null],
        ['small', 'Small', null, 1, 1, 'A jar'],
      ]);
    });
  });

  group('QRPartSession', () {
    LuggageQRPayload part(int number, {String sid = 'aaaaaaaaaaaa', int total = 2}) => LuggageQRPayload(
      id: 'big',
      name: 'Big bag',
      rows: [LuggageQRRow(barcode: 'b$number', name: 'Item $number', quantity: 1)],
      sid: sid,
      part: number,
      total: total,
    );

    test('collects the parts in any order and joins them in part order', () {
      var session = QRPartSession.collect(null, part(2));
      expect([session.collected, session.isComplete], [1, false]);
      session = QRPartSession.collect(session, part(2));
      expect(session.collected, 1);
      session = QRPartSession.collect(session, part(1));

      expect(session.isComplete, isTrue);
      final whole = session.assemble();
      expect([whole.id, whole.name, whole.isMultiPart], ['big', 'Big bag', false]);
      expect([for (final row in whole.rows) row.barcode], ['b1', 'b2']);
    });

    test('starts again on a part of another code', () {
      final session = QRPartSession.collect(QRPartSession.collect(null, part(1)), part(1, sid: 'bbbbbbbbbbbb', total: 3));

      expect([session.sid, session.total, session.collected], ['bbbbbbbbbbbb', 3, 1]);
    });
  });

  group('LuggageQRRow.toProduct', () {
    test('makes the item from what the code holds', () {
      const row = LuggageQRRow(barcode: '3017620422003', name: 'Nutella', brand: 'Ferrero', quantity: 2);

      expect(row.toProduct().toJson(), {
        'id': '',
        'barcode': '3017620422003',
        'name': 'Nutella',
        'brand': 'Ferrero',
        'resolved': true,
        'quantity': 2,
        'addedAt': '',
      });
    });

    test('says which barcode it is when nobody knew it', () {
      final product = const LuggageQRRow(barcode: '999', name: '999', quantity: 1, unresolved: true).toProduct();

      expect((product.resolved, product.description), (false, 'Barcode: 999'));
    });
  });
}
