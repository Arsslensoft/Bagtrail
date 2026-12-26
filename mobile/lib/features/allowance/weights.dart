import 'package:collection/collection.dart';
import 'package:intl/intl.dart';

import '../../models/luggage.dart';
import '../../models/product.dart';
import 'item_text.dart';
import 'net_content.dart';

/// Typical weight of one unit, in grams, for things people pack. The first
/// entry that matches wins, so specific names come before general ones
/// ("laptop charger" before "laptop", "phone case" before "phone").
const List<(List<String>, int)> _typicalGrams = [
  (['power bank', 'powerbank', 'battery pack'], 250),
  (['laptop charger', 'macbook charger', 'usb-c charger', 'power adapter'], 300),
  (['charger', 'charging block', 'wall plug'], 120),
  (['cable', 'cord', 'lightning', 'usb-c', 'usb'], 50),
  (['travel adapter', 'plug adapter', 'adapter', 'adaptor', 'converter'], 120),
  (['phone case', 'case'], 60),
  (['laptop', 'macbook', 'chromebook', 'notebook computer'], 1600),
  // Before the tablet computer, so a box of tablets is not taken for one.
  (['medicine', 'medication', 'pills', 'tablets', 'capsules', 'vitamins'], 80),
  (['tablet', 'ipad'], 500),
  (['e-reader', 'kindle', 'kobo'], 200),
  (['headphones', 'headphone', 'headset'], 280),
  (['earbuds', 'airpods', 'earphones', 'earplugs'], 60),
  (['phone', 'iphone', 'smartphone', 'mobile'], 200),
  (['smartwatch', 'smart watch', 'apple watch', 'fitness tracker'], 40),
  (['watch'], 100),
  (['camera lens', 'lens'], 400),
  (['camera', 'gopro', 'action cam'], 650),
  (['tripod'], 900),
  (['drone'], 900),
  (['nintendo switch', 'game console', 'console', 'controller'], 400),
  (['hair dryer', 'hairdryer', 'blow dryer'], 550),
  (['straightener', 'curling iron', 'curling wand', 'hair iron'], 350),
  (['electric toothbrush'], 120),
  (['toothbrush'], 20),
  (['toothpaste'], 120),
  (['electric shaver', 'shaver', 'trimmer', 'epilator'], 250),
  (['razor'], 80),
  (['shampoo', 'conditioner', 'shower gel', 'body wash'], 300),
  (['sunscreen', 'sun cream', 'suncream', 'sun lotion'], 200),
  (['perfume', 'cologne', 'eau de parfum', 'eau de toilette', 'fragrance'], 250),
  (['deodorant', 'antiperspirant'], 150),
  (['lotion', 'moisturiser', 'moisturizer', 'cream'], 150),
  (['makeup bag', 'cosmetic bag', 'toiletry bag', 'wash bag', 'washbag', 'dopp kit'], 350),
  (['makeup', 'lipstick', 'mascara', 'foundation', 'concealer'], 40),
  (['hairbrush', 'hair brush', 'comb'], 60),
  (['first aid kit'], 300),
  (['down jacket', 'puffer'], 600),
  (['raincoat', 'rain jacket', 'windbreaker'], 400),
  (['winter coat', 'coat', 'parka'], 1400),
  (['blazer', 'suit jacket'], 800),
  (['jacket', 'fleece'], 800),
  (['suit'], 1500),
  (['hoodie', 'sweatshirt'], 600),
  (['sweater', 'jumper', 'pullover', 'cardigan'], 450),
  (['t-shirt', 'tshirt', 'tee', 'tank top', 'top'], 160),
  (['shirt', 'blouse', 'polo'], 220),
  (['dress'], 350),
  (['skirt'], 250),
  (['jeans', 'denim'], 650),
  (['trousers', 'pants', 'chinos', 'joggers', 'sweatpants'], 450),
  (['leggings', 'tights'], 200),
  (['shorts'], 250),
  (['swimsuit', 'swimwear', 'bikini', 'swim trunks', 'swimming costume'], 150),
  (['pyjamas', 'pajamas', 'nightdress'], 300),
  (['underwear', 'boxers', 'briefs', 'knickers', 'panties', 'bra'], 60),
  (['socks', 'sock'], 50),
  (['scarf', 'gloves', 'beanie', 'hat', 'cap'], 120),
  (['belt'], 150),
  (['tie'], 50),
  (['hiking boots', 'boots'], 1400),
  (['sneakers', 'trainers', 'running shoes'], 800),
  (['sandals', 'flip flops', 'flip-flops', 'slippers'], 300),
  (['heels', 'shoes', 'loafers'], 900),
  (['book', 'guidebook', 'novel'], 350),
  (['notebook', 'journal', 'diary'], 250),
  (['passport', 'documents', 'tickets'], 40),
  (['wallet', 'purse'], 120),
  (['sunglasses', 'glasses', 'spectacles'], 50),
  (['umbrella'], 350),
  (['water bottle', 'flask', 'thermos'], 300),
  (['travel pillow', 'neck pillow', 'pillow'], 300),
  (['beach towel'], 600),
  (['towel'], 450),
  (['blanket'], 800),
  (['backpack', 'rucksack'], 700),
  (['tote', 'bag'], 250),
  (['toy', 'teddy'], 200),
];

/// Assumed for an item nothing is known about.
const unknownItemGrams = 250.0;

/// Assumed for an empty bag whose weight was not entered, by kind.
const typicalEmptyKg = {LuggageKind.checked: 4.0, LuggageKind.cabin: 2.5};

/// Assumed for an empty bag of unknown kind whose weight was not entered.
const typicalEmptyKgUnknown = 3.0;

/// How a weight was arrived at.
enum WeightSource {
  /// The traveller weighed it.
  entered,

  /// The pack size from the product database, plus packaging.
  pack,

  /// What such an item usually weighs.
  typical,

  /// Nothing is known about the item.
  guess,
}

class ItemWeight {
  const ItemWeight(this.grams, this.source);

  /// One unit.
  final double grams;
  final WeightSource source;

  @override
  bool operator ==(Object other) => other is ItemWeight && other.grams == grams && other.source == source;

  @override
  int get hashCode => Object.hash(grams, source);

  @override
  String toString() => 'ItemWeight($grams, ${source.name})';
}

/// Packaging on top of the printed net content: a bottle, a tube, a box.
double _withPackaging(double netGrams) => (netGrams * 1.1 + 20).roundToDouble();

double? typicalGrams(Product product) {
  final text = itemText(product);
  return _typicalGrams.firstWhereOrNull((entry) => hasKeyword(text, entry.$1))?.$2.toDouble();
}

/// The weight of one unit: as entered, else from its pack size, else typical for its kind.
ItemWeight itemWeight(Product product) {
  if (product.weightGrams case final grams?) return ItemWeight(grams, WeightSource.entered);
  final net = parseNetContent(product.netContent);
  // A millilitre of a toiletry or a drink weighs about a gram.
  final netGrams = net?.grams?.toDouble() ?? net?.ml?.toDouble() ?? product.volumeMl;
  if (netGrams != null) return ItemWeight(_withPackaging(netGrams), WeightSource.pack);
  final typical = typicalGrams(product);
  if (typical != null) return ItemWeight(typical, WeightSource.typical);
  return const ItemWeight(unknownItemGrams, WeightSource.guess);
}

/// One line of the bag: an item, what one of it weighs, and all of them together.
typedef BagWeightLine = ({Product product, ItemWeight weight, double lineGrams});

class BagWeight {
  const BagWeight({
    required this.totalKg,
    required this.emptyKg,
    required this.emptyAssumed,
    required this.itemsKg,
    required this.enteredUnits,
    required this.totalUnits,
    required this.items,
  });

  final double totalKg;
  final double emptyKg;

  /// True when the empty bag's weight is assumed.
  final bool emptyAssumed;
  final double itemsKg;

  /// Items whose weight was entered, against all items, counting each unit.
  final int enteredUnits;
  final int totalUnits;

  /// Heaviest lines first.
  final List<BagWeightLine> items;
}

BagWeightLine _line(Product product) {
  final weight = itemWeight(product);
  return (product: product, weight: weight, lineGrams: weight.grams * product.quantity);
}

double _kg(double grams) => (grams / 100).round() / 10;

/// The bag's weight from what is in it. An estimate unless every item and the bag were weighed.
BagWeight bagWeight(Luggage luggage) {
  final items = [for (final product in luggage.products) _line(product)];
  // Stable, as JavaScript's sort is: lines of the same weight keep their order.
  mergeSort(items, compare: (a, b) => b.lineGrams.compareTo(a.lineGrams));
  final itemsGrams = items.fold<double>(0, (sum, i) => sum + i.lineGrams);
  final emptyAssumed = luggage.emptyWeightKg == null;
  final emptyKg = luggage.emptyWeightKg ?? typicalEmptyKg[luggage.kind] ?? typicalEmptyKgUnknown;
  return BagWeight(
    totalKg: _kg(itemsGrams + emptyKg * 1000),
    emptyKg: emptyKg,
    emptyAssumed: emptyAssumed,
    itemsKg: _kg(itemsGrams),
    enteredUnits: items.where((i) => i.weight.source == WeightSource.entered).fold(0, (sum, i) => sum + i.product.quantity),
    totalUnits: items.fold(0, (sum, i) => sum + i.product.quantity),
    items: items,
  );
}

/// `850 g`, `1.2 kg`, in the phone's locale.
String formatGrams(double grams) =>
    grams < 1000 ? '${grams.round()} g' : '${NumberFormat.decimalPattern().format((grams / 100).round() / 10)} kg';
