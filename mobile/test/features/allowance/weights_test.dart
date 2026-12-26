import 'package:bagtrail/features/allowance/bag_allowance.dart';
import 'package:bagtrail/features/allowance/format.dart';
import 'package:bagtrail/features/allowance/item_text.dart';
import 'package:bagtrail/features/allowance/liquids.dart';
import 'package:bagtrail/features/allowance/net_content.dart';
import 'package:bagtrail/features/allowance/weights.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

Product _item({
  String id = 'product-1',
  String name = 'Nutella',
  String? brand,
  double? weightGrams,
  String? netContent,
  double? volumeMl,
  int quantity = 1,
}) => makeProduct(
  id: id,
  name: name,
  quantity: quantity,
  change: (p) => p.copyWith(brand: brand, weightGrams: weightGrams, netContent: netContent, volumeMl: volumeMl),
);

void main() {
  group('parseNetContent', () {
    for (final (text, expected) in [
      ('250 ml', const NetContent(ml: 250)),
      ('250ml', const NetContent(ml: 250)),
      ('1,5 L', const NetContent(ml: 1500)),
      ('33 cl', const NetContent(ml: 330)),
      ('6 x 33 cl', const NetContent(ml: 1980)),
      ('3.4 fl oz (100 ml)', const NetContent(ml: 100)),
      ('3.4 fl. oz', const NetContent(ml: 100)),
      ('1.7 fl oz', const NetContent(ml: 50)),
      ('6.8 fl oz', const NetContent(ml: 201)),
      ('2 x 3.4 fl oz', const NetContent(ml: 201)),
      ('16.9 fl oz (500 ml)', const NetContent(ml: 500)),
      ('12 oz (340 g)', const NetContent(grams: 340)),
      ('500 g', const NetContent(grams: 500)),
      ('1kg', const NetContent(grams: 1000)),
      ('12 oz', const NetContent(grams: 340)),
      ('Net wt. 2 lb', const NetContent(grams: 907)),
    ]) {
      test('reads "$text"', () => expect(parseNetContent(text), expected));
    }

    for (final text in [null, '', 'family size', '12 pieces', '0 ml', '5 golf balls']) {
      test('finds no size in "$text"', () => expect(parseNetContent(text), isNull));
    }

    for (final (label, text) in [
      ('a count too long for an int', '${'9' * 30} x 33 cl'),
      ('a size too long for a double', '${'9' * 400} ml'),
      ('a size that overflows once converted', '${'9' * 308} l'),
      ('more than a bag could hold', '2000 l'),
    ]) {
      test('finds no size in $label, without throwing', () => expect(parseNetContent(text), isNull));
    }

    // The text reaches the phone from other phones too, at any length.
    for (final (label, text) in [
      ('a long run of digits', '1' * 10000),
      ('long runs of digits and decimals', '${'1' * 5000}.${'2' * 5000}'),
      ('many multipacks with no unit', '12 x ' * 5000),
      ('digits followed by many spaces', '7${' ' * 10000}'),
    ]) {
      test('reads $label at once', () {
        final watch = Stopwatch()..start();
        expect(parseNetContent(text), isNull);
        expect(watch.elapsedMilliseconds, lessThan(200));
      });
    }

    test('reads a size after a long run of digits elsewhere, within what it reads', () {
      expect(parseNetContent('Lot 0123456789 250 ml'), const NetContent(ml: 250));
    });
  });

  group('hasKeyword', () {
    test('matches whole words and plurals only', () {
      expect(hasKeyword('usb-c cables', ['cable']), isTrue);
      expect(hasKeyword('two t-shirts', ['t-shirt']), isTrue);
      expect(hasKeyword('cabled sweater', ['cable']), isFalse);
      expect(hasKeyword('suitcase', ['case', 'suit']), isFalse);
      expect(hasKeyword('laptop', ['top']), isFalse);
    });
  });

  group('itemWeight', () {
    test('uses the weight the traveller entered', () {
      expect(itemWeight(_item(name: 'Laptop', weightGrams: 1240)), const ItemWeight(1240, WeightSource.entered));
    });

    test('works from the pack size, plus packaging', () {
      expect(itemWeight(_item(name: 'Nutella', netContent: '400 g')), const ItemWeight(460, WeightSource.pack));
      expect(itemWeight(_item(name: 'Shampoo', netContent: '250 ml')), const ItemWeight(295, WeightSource.pack));
      expect(itemWeight(_item(name: 'Shampoo', volumeMl: 100)), const ItemWeight(130, WeightSource.pack));
    });

    test('knows what common things weigh, specific names first', () {
      expect(itemWeight(_item(name: 'MacBook Air')), const ItemWeight(1600, WeightSource.typical));
      expect(itemWeight(_item(name: 'Laptop charger')).grams, 300);
      expect(itemWeight(_item(name: 'Ibuprofen tablets')).grams, 80);
      expect(itemWeight(_item(name: 'iPad', brand: 'Apple')).grams, 500);
      expect(itemWeight(_item(name: 'Running shoes')).grams, 800);
      expect(itemWeight(_item(name: 'Socks')).grams, 50);
    });

    test('guesses for things it knows nothing about', () {
      expect(itemWeight(_item(name: 'Gift for Ana')), const ItemWeight(unknownItemGrams, WeightSource.guess));
    });
  });

  group('bagWeight', () {
    test('adds up the items and the empty bag, heaviest lines first', () {
      final weight = bagWeight(
        makeLuggage(
          products: [
            _item(id: 'socks', name: 'Socks', quantity: 6),
            _item(id: 'laptop', name: 'Laptop', weightGrams: 1500),
          ],
          change: (l) => l.copyWith(kind: LuggageKind.checked),
        ),
      );

      expect(
        [weight.itemsKg, weight.emptyKg, weight.emptyAssumed, weight.totalKg, weight.enteredUnits, weight.totalUnits],
        [1.8, 4, true, 5.8, 1, 7],
      );
      expect(
        [
          for (final i in weight.items) [i.product.id, i.lineGrams],
        ],
        [
          ['laptop', 1500],
          ['socks', 300],
        ],
      );
    });

    test('uses the empty weight the traveller entered', () {
      final entered = bagWeight(makeLuggage(change: (l) => l.copyWith(kind: LuggageKind.cabin, emptyWeightKg: 2.1)));
      expect([entered.totalKg, entered.emptyAssumed], [2.1, false]);
      expect(bagWeight(makeLuggage(change: (l) => l.copyWith(kind: LuggageKind.cabin))).emptyKg, 2.5);
      expect(bagWeight(makeLuggage()).emptyKg, 3);
    });
  });

  group('formatGrams', () {
    test('switches to kilograms from 1 kg', () {
      expect(formatGrams(850), '850 g');
      expect(formatGrams(1240), '1.2 kg');
    });
  });

  test('formatKg shows at most one decimal', () {
    expect(formatKg(23), '23 kg');
    expect(formatKg(5.64), '5.6 kg');
  });

  group('liquids', () {
    test('knows a liquid by its volume, its pack size or its name', () {
      expect(isLiquid(_item(name: 'Mystery', volumeMl: 50)), isTrue);
      expect(isLiquid(_item(name: 'Mystery', netContent: '75 ml')), isTrue);
      expect(isLiquid(_item(name: 'Sunscreen SPF 50')), isTrue);
      expect(isLiquid(_item(name: 'Toothpaste')), isTrue);
    });

    test('does not take empty containers or solids for liquids', () {
      expect(isLiquid(_item(name: 'Water bottle')), isFalse);
      expect(isLiquid(_item(name: 'Nutella', netContent: '400 g')), isFalse);
      expect(isLiquid(_item(name: 'Waterproof jacket')), isFalse);
    });

    test('weighs and checks an item whose pack size is absurd as one without a size', () {
      final item = _item(name: 'Shampoo', netContent: '${'9' * 30} x 1 l');
      expect([isLiquid(item), liquidMl(item)], [true, null]);
      expect(itemWeight(item).source, isNot(WeightSource.pack));
    });

    test('reads the volume as entered, else from the pack size', () {
      expect(liquidMl(_item(volumeMl: 90, netContent: '250 ml')), 90);
      expect(liquidMl(_item(netContent: '250 ml')), 250);
      expect(liquidMl(_item(name: 'Shampoo')), isNull);
    });
  });

  group('checkBagAllowance', () {
    test('is over when the bag weighs more than its limit', () {
      final heavy = makeLuggage(
        products: [_item(name: 'Laptop', weightGrams: 9000)],
        change: (l) => l.copyWith(kind: LuggageKind.cabin, allowanceKg: 8),
      );
      expect(checkBagAllowance(heavy).over, isTrue);
      expect(checkBagAllowance(heavy.copyWith(allowanceKg: 23)).over, isFalse);
      expect(checkBagAllowance(makeLuggage(products: heavy.products)).over, isFalse);
    });
  });
}
