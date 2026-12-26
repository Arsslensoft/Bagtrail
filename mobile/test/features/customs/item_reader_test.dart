import 'package:bagtrail/features/customs/item_reader.dart';
import 'package:bagtrail/features/customs/keywords.dart';
import 'package:bagtrail/features/customs/traits.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

Product _item(String name, {String? brand, String? description, String? netContent, double? volumeMl}) => Product(
  id: name,
  barcode: itemCode(name),
  name: name,
  brand: brand,
  description: description,
  netContent: netContent,
  volumeMl: volumeMl,
  quantity: 1,
  addedAt: '2026-01-01T00:00:00.000Z',
);

ItemFacts _read(String name, {String? description, String? netContent, double? volumeMl}) =>
    const ItemReader().read(_item(name, description: description, netContent: netContent, volumeMl: volumeMl));

class _Model implements TraitModel {
  const _Model(this.found, {this.not = const {}});
  final Set<ItemTrait> found, not;
  @override
  Set<ItemTrait> traits(String text) => found;
  @override
  Set<ItemTrait> ruledOut(String text) => not;
}

void main() {
  test('reads kinds and sizes', () {
    for (final (name, kind, litres) in [
      ('Strongbow cider 10 x 440ml', 'cider', 4.4),
      ('Moët & Chandon Brut Impérial 75cl', 'sparkling_wine', 0.75),
      ("Taylor's 10 Year Old Tawny Port 750ml", 'fortified_wine', 0.75),
      ('Johnnie Walker Black Label 70cl', 'spirits', 0.7),
      ('Penfolds Shiraz 750ml', 'wine', 0.75),
      ('Boukha Bokobsa 1L', 'spirits', 1.0),
      ('Heineken 6x33cl', 'beer', 1.98),
      ('Vin rouge 1,5 l', 'wine', 1.5),
    ]) {
      final facts = _read(name);
      expect(facts.kind, kind, reason: name);
      expect(facts.litresPerUnit, closeTo(litres, 1e-9), reason: name);
      expect(facts.sizeSource, SizeSource.stated, reason: name);
    }
    final heets = _read('Heets Amber Selection carton', description: 'heated tobacco sticks for IQOS');
    expect((heets.kind, heets.countPerUnit, heets.sizeSource), ('heated_tobacco', 200, SizeSource.typical));
    final tobacco = _read('Golden Virginia rolling tobacco 50g');
    expect((tobacco.kind, tobacco.gramsPerUnit), ('smoking_tobacco', 50));
    final cigarettes = _read('Marlboro Red 200 cigarettes');
    expect((cigarettes.kind, cigarettes.countPerUnit, cigarettes.sizeSource), ('cigarettes', 200, SizeSource.stated));
  });

  test('takes the strength from the text, or the usual one', () {
    expect(_read('Liqueur 17% 70cl').abv, 17);
    expect(_read('Vodka 70cl').abv, 40);
    expect(_read('Red wine').abv, 12.5);
  });

  test('a size the traveller entered beats the name, and a missing one is not made up', () {
    expect(_read('Gin 70cl', volumeMl: 500).litresPerUnit, 0.5);
    expect(_read('Gin', netContent: '1 L').litresPerUnit, 1);
    final gin = _read('Gin');
    expect((gin.litresPerUnit, gin.sizeSource), (0, SizeSource.unknown));
    final wine = _read('Merlot');
    expect((wine.litresPerUnit, wine.sizeSource), (0.75, SizeSource.typical));
  });

  test('finds traits, with the wider ones they imply', () {
    expect(_read('Iberico salami').traits, {ItemTrait.meat, ItemTrait.food});
    expect(_read('Diazepam 5mg').traits, {ItemTrait.medPsychotropic, ItemTrait.medicine});
    expect(_read('Cohiba cigars', description: 'Habanos').traits, containsAll([ItemTrait.cigars, ItemTrait.cuban]));
    expect(_read('DJI Mini 4 Pro drone').traits, contains(ItemTrait.drone));
  });

  test('everyday things are not taken for goods customs asks about', () {
    for (final name in [
      'T-shirts',
      'Ginger beer',
      'Ginger ale 1.5L',
      'Lemon soda',
      'Wine glasses',
      'USB-C port hub',
      'Alcohol-free beer 33cl',

      'Honey shampoo', //
      'Apple Watch', 'Fruit of the Loom socks', 'Leather jacket', 'Toothbrush',
    ]) {
      final facts = _read(name);
      expect(facts.kind, 'none', reason: name);
      expect(
        facts.categories.toSet().intersection({'medicine', 'biosecurity', 'alcohol_tobacco'}),
        isEmpty,
        reason: '$name: ${facts.traits}',
      );
    }
  });

  test('a dessert with a drink in its name is food, not alcohol', () {
    final facts = _read('Rum raisin ice cream');
    expect((facts.kind, facts.categories.single), ('none', 'biosecurity'));
  });

  test('a model adds traits the keywords miss', () {
    const reader = ItemReader(model: _Model({ItemTrait.dairy}));
    expect(reader.read(_item('Tomme de Savoie')).categories, ['biosecurity']);
    expect(reader.read(_item('Salami')).traits, containsAll([ItemTrait.meat, ItemTrait.dairy]));
  });

  test('a model that is sure clears what only sounds like something', () {
    final everything = ItemTrait.values.toSet();
    final reader = ItemReader(model: _Model(const {}, not: everything));
    // "Salami" stands in for any name the keywords read wrong.
    expect(_read('Salami').categories, ['biosecurity']);
    expect(reader.read(_item('Salami')).traits, isEmpty);
    expect(reader.read(_item('Salami')).categories, isEmpty);
    // Unsure of one trait of the category, it leaves the category.
    final unsure = ItemReader(model: _Model(const {}, not: everything.difference({ItemTrait.food})));
    expect(unsure.read(_item('Salami')).categories, ['biosecurity']);
    expect(unsure.read(_item('Salami')).traits, {ItemTrait.food});
  });

  test('no model clears a controlled medicine, a weapon or the like', () {
    final reader = ItemReader(model: _Model(const {}, not: ItemTrait.values.toSet()));
    for (final (name, trait) in [
      ('Codeine tablets', ItemTrait.medNarcotic),
      ('Xanax', ItemTrait.medPsychotropic),
      ('Adderall', ItemTrait.medAmphetamine),
      ('Pepper spray', ItemTrait.selfDefence),
      ('Switchblade', ItemTrait.blade),
    ]) {
      expect(keywordTraits(foldText(name)), contains(trait), reason: name);
      expect(reader.read(_item(name)).traits, contains(trait), reason: name);
    }
    expect(reader.read(_item('Codeine tablets')).categories, ['medicine']);
  });
}
