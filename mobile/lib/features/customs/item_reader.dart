/// Reads what an item is from its name, brand and description: its traits,
/// and for alcohol and tobacco the kind, strength and size the allowances
/// count. All of it happens on the phone.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import 'item_model.dart';
import 'keywords.dart';
import 'traits.dart';

/// Where a size came from.
enum SizeSource {
  /// In the item's text, or entered by the traveller.
  stated,

  /// Not given, so the usual size of such an item.
  typical,

  /// Not given, and such items come in many sizes.
  unknown,
}

/// What was read from one item.
class ItemFacts {
  const ItemFacts({
    this.traits = const {},
    this.categories = const [],
    this.kind = 'none',
    this.abv = 0,
    this.litresPerUnit = 0,
    this.countPerUnit = 0,
    this.gramsPerUnit = 0,
    this.millilitresPerUnit = 0,
    this.sizeSource = SizeSource.unknown,
  });

  final Set<ItemTrait> traits;

  /// The customs tags' categories: the keyword rules' and the traits'.
  final List<String> categories;

  /// What the allowances count it as; `none` for anything but alcohol and tobacco.
  final String kind;
  final double abv;
  final double litresPerUnit;
  final double countPerUnit;
  final double gramsPerUnit;
  final double millilitresPerUnit;
  final SizeSource sizeSource;
}

/// The trained model, or null until it is read, a moment after it is first
/// asked for: the keyword rules read alone meanwhile.
final traitModelProvider = Provider<TraitModel?>((ref) => ref.watch(itemModelProvider).value);

final itemReaderProvider = Provider<ItemReader>((ref) => ItemReader(model: ref.watch(traitModelProvider)));

const _categories = ['medicine', 'biosecurity', 'alcohol_tobacco', 'battery_electronics', 'high_value'];

/// What stays when the keywords find it, whatever the model thinks: carrying
/// one of these unaware costs a traveller the most.
const _neverRuledOut = {
  ItemTrait.medAmphetamine, ItemTrait.medNarcotic, ItemTrait.medPseudoephedrine, ItemTrait.medPsychotropic, ItemTrait.cannabis, //
  ItemTrait.weapon, ItemTrait.blade, ItemTrait.selfDefence, ItemTrait.radarLaser,
};

/// Whether an item with none of the traits in [not] can't be in [category].
bool _allRuledOut(String category, Set<ItemTrait> not) => ItemTrait.values.where((trait) => trait.category == category).every(not.contains);

class ItemReader {
  const ItemReader({this.model});

  final TraitModel? model;

  ItemFacts read(Product product) {
    final text = itemText(product);
    // The keywords know words, and the model what they mean together: it may
    // say that a coffee grinder is no food.
    final not = {...?model?.ruledOut(text)}..removeAll(_neverRuledOut);
    final found = withImplied({...withImplied(keywordTraits(text)).difference(not), ...?model?.traits(text)});
    final named = keywordCategories(text).where((category) => !_allRuledOut(category, not)).toSet();
    final categories = [
      for (final category in _categories)
        if (named.contains(category) || found.any((trait) => trait.category == category)) category,
    ];
    final kinds = [
      for (final trait in found)
        if (trait.kind != null) trait,
    ];
    if (kinds.isEmpty) return ItemFacts(traits: found, categories: categories);
    final size = _size(product, text, _strictest(kinds).kind!);
    return ItemFacts(
      traits: found,
      categories: categories,
      kind: size.kind,
      abv: size.abv,
      litresPerUnit: size.litresPerUnit,
      countPerUnit: size.countPerUnit,
      gramsPerUnit: size.gramsPerUnit,
      millilitresPerUnit: size.millilitresPerUnit,
      sizeSource: size.sizeSource,
    );
  }
}

/// Of several kinds, the one with the smallest allowances: spirits before
/// fortified wine before wine, so a doubt never frees an item.
ItemTrait _strictest(List<ItemTrait> kinds) {
  const order = [
    ItemTrait.spirits, ItemTrait.fortifiedWine, ItemTrait.sparklingWine, ItemTrait.wine, ItemTrait.otherAlcohol, ItemTrait.cider, //
    ItemTrait.beer, ItemTrait.heatedTobacco, ItemTrait.cigarettes, ItemTrait.cigarillos, ItemTrait.cigars, ItemTrait.smokingTobacco,
    ItemTrait.vape,
  ];
  return kinds.reduce((a, b) => order.indexOf(a) <= order.indexOf(b) ? a : b);
}

/// The usual strength of each kind, where the item doesn't give its own.
const typicalAbv = {
  'beer': 5.0,
  'cider': 5.0,
  'wine': 12.5,
  'sparkling_wine': 12.0,
  'fortified_wine': 19.0,
  'spirits': 40.0,
  'other_alcohol': 5.0,
};

final _strength = RegExp(r'(\d{1,2}(?:[.,]\d{1,2})?)\s*(?:%|° ?(?:alc|vol)?|degrees)');

/// `10 x 440ml`, `50g`, `1.5 L`, `20 cigarettes`: how many, of what size.
final _measure = RegExp(
  r'(?:(\d{1,3})\s*[x×*]\s*)?(\d{1,5}(?:[.,]\d{1,3})?)\s*(ml|cl|dl|litres?|liters?|ltr|l|fl\.? ?oz|kg|kilos?|g|gr|grams?|grammes?)\b',
);
final _count = RegExp(r'(\d{1,4})\s*(?:x\s*)?(?:cigarettes?|cigarillos?|cigars?|sticks?|pcs|pieces|heets|cigares?)\b');
final _boxOf = RegExp(r'(?:pack|box|carton|case|tin)s?\s*(?:of|de)\s*(\d{1,4})\b');
final _carton = RegExp(r'\b(?:cartons?|cartouches?|sleeve)\b');

double _number(String text) => double.parse(text.replaceAll(',', '.'));

({double? ml, double? grams}) _measured(String text) {
  double? ml, grams;
  for (final match in _measure.allMatches(text)) {
    final amount = _number(match[2]!) * (match[1] == null ? 1 : int.parse(match[1]!));
    final unit = match[3]!;
    final inMl = switch (unit) {
      'ml' => 1.0,
      'cl' => 10.0,
      'dl' => 100.0,
      _ when unit.endsWith('oz') => 29.5735,
      _ when unit.startsWith('l') => 1000.0,
      _ => null,
    };
    if (inMl != null) {
      ml ??= amount * inMl;
    } else {
      grams ??= amount * (unit.startsWith('k') ? 1000 : 1);
    }
  }
  return (ml: ml, grams: grams);
}

/// [value] when it is a plausible amount for one unit, else 0 (unknown).
double _within(double? value, double most) => value == null || !(value > 0 && value <= most) ? 0 : value;

/// The kind's strength and the size of one unit.
ItemFacts _size(Product product, String text, String kind) {
  final size = _measured('$text ${product.netContent?.toLowerCase() ?? ''}');
  // What the traveller or the product database gave beats the name.
  final entered = product.volumeMl != null && product.volumeMl! > 0 ? product.volumeMl!.toDouble() : null;
  final ml = entered ?? size.ml;
  SizeSource source(double amount, {bool typical = false}) => amount == 0
      ? SizeSource.unknown
      : typical
      ? SizeSource.typical
      : SizeSource.stated;

  if (typicalAbv[kind] case final usual?) {
    final stated = _strength.firstMatch(text);
    final abv = _within(stated == null ? null : _number(stated[1]!), 96);
    var litres = _within(ml == null ? null : ml / 1000, 30);
    // Wine is nearly always sold by the 75 cl bottle; other drinks aren't.
    final typical = litres == 0 && (kind == 'wine' || kind == 'sparkling_wine');
    if (typical) litres = 0.75;
    return ItemFacts(
      kind: kind,
      abv: abv == 0 ? usual : abv,
      litresPerUnit: litres,
      sizeSource: source(litres, typical: typical),
    );
  }
  if (kind == 'e_liquid') {
    final amount = _within(ml, 1000);
    return ItemFacts(kind: kind, millilitresPerUnit: amount, sizeSource: source(amount));
  }
  if (kind == 'smoking_tobacco') {
    final amount = _within(size.grams, 5000);
    return ItemFacts(kind: kind, gramsPerUnit: amount, sizeSource: source(amount));
  }
  // Cigarettes, cigarillos, cigars and heated tobacco are counted.
  final written = _count.firstMatch(text)?[1] ?? _boxOf.firstMatch(text)?[1];
  var count = _within(written == null ? null : _number(written), 5000);
  final typical = count == 0;
  if (typical) count = _carton.hasMatch(text) ? 200 : (kind == 'cigars' ? 1 : 20);
  return ItemFacts(
    kind: kind,
    countPerUnit: count,
    sizeSource: source(count, typical: typical),
  );
}
