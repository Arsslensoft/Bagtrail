/// What an item can be, as far as customs rules care. The reader finds an
/// item's traits; the rule files say which traits each restriction is about.
library;

/// One thing an item can be. [json] names it in the rule files and in the
/// model's outputs, [topic] is the kind of goods its advice is about, and
/// [category] the customs tag it gives, if any.
enum ItemTrait {
  medicine('medicine', topic: 'medicine', category: 'medicine'),
  medAmphetamine('med_amphetamine', topic: 'medicine', category: 'medicine', implies: medicine),
  medNarcotic('med_narcotic', topic: 'medicine', category: 'medicine', implies: medicine),
  medPseudoephedrine('med_pseudoephedrine', topic: 'medicine', category: 'medicine', implies: medicine),
  medPsychotropic('med_psychotropic', topic: 'medicine', category: 'medicine', implies: medicine),
  medHerbal('med_herbal', topic: 'medicine', category: 'medicine', implies: medicine),
  cannabis('cannabis', topic: 'medicine', category: 'medicine'),

  food('food', topic: 'biosecurity', category: 'biosecurity'),
  meat('meat', topic: 'biosecurity', category: 'biosecurity', implies: food),
  dairy('dairy', topic: 'biosecurity', category: 'biosecurity', implies: food),
  fish('fish', topic: 'biosecurity', category: 'biosecurity', implies: food),
  caviar('caviar', topic: 'biosecurity', category: 'biosecurity', implies: fish),
  egg('egg', topic: 'biosecurity', category: 'biosecurity', implies: food),
  honey('honey', topic: 'biosecurity', category: 'biosecurity', implies: food),
  fruitVeg('fruit_veg', topic: 'biosecurity', category: 'biosecurity', implies: food),
  plant('plant', topic: 'biosecurity', category: 'biosecurity'),
  wood('wood', topic: 'biosecurity', category: 'biosecurity'),
  palm('palm', topic: 'biosecurity', category: 'biosecurity', implies: plant),
  henna('henna', topic: 'other'),
  betel('betel', topic: 'other', category: 'biosecurity'),
  chewingGum('chewing_gum', topic: 'other'),
  outdoorGear('outdoor_gear', topic: 'biosecurity'),

  beer('beer', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'beer'),
  cider('cider', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'cider'),
  wine('wine', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'wine'),
  sparklingWine('sparkling_wine', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'sparkling_wine'),
  fortifiedWine('fortified_wine', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'fortified_wine'),
  spirits('spirits', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'spirits'),
  otherAlcohol('other_alcohol', topic: 'alcohol', category: 'alcohol_tobacco', kind: 'other_alcohol'),
  cigarettes('cigarettes', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'cigarettes'),
  cigarillos('cigarillos', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'cigarillos'),
  cigars('cigars', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'cigars'),
  smokingTobacco('smoking_tobacco', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'smoking_tobacco'),
  heatedTobacco('heated_tobacco', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'heated_tobacco'),
  vape('vape', topic: 'tobacco', category: 'alcohol_tobacco', kind: 'e_liquid'),
  shisha('shisha', topic: 'tobacco', category: 'alcohol_tobacco'),
  smokelessTobacco('smokeless_tobacco', topic: 'tobacco', category: 'alcohol_tobacco'),
  nicotinePouch('nicotine_pouch', topic: 'tobacco', category: 'alcohol_tobacco'),
  cuban('cuban', topic: 'tobacco', category: 'alcohol_tobacco'),

  battery('battery', topic: 'electronics', category: 'battery_electronics'),
  phone('phone', topic: 'electronics', category: 'battery_electronics'),
  drone('drone', topic: 'electronics', category: 'battery_electronics'),
  radio('radio', topic: 'electronics', category: 'battery_electronics'),
  opticsGps('optics_gps', topic: 'electronics'),
  radarLaser('radar_laser', topic: 'electronics'),

  jewellery('jewellery', topic: 'valuables', category: 'high_value'),
  preciousMetal('precious_metal', topic: 'valuables', category: 'high_value'),
  cash('cash', topic: 'cash', category: 'high_value'),
  antique('antique', topic: 'valuables', category: 'high_value'),

  weapon('weapon', topic: 'other'),
  blade('blade', topic: 'other'),
  selfDefence('self_defence', topic: 'other'),
  fireworks('fireworks', topic: 'other'),
  toyGun('toy_gun', topic: 'other'),
  drugGear('drug_gear', topic: 'other'),
  gambling('gambling', topic: 'other'),
  protectedSpecies('protected_species', topic: 'other'),
  usedClothes('used_clothes', topic: 'other');

  const ItemTrait(this.json, {required this.topic, this.category, this.kind, this.implies});

  final String json;

  /// `medicine`, `biosecurity`, `alcohol`, `tobacco`, `cash`, `valuables`,
  /// `electronics` or `other`, which a tick on the advice is kept by.
  final String topic;
  final String? category;

  /// What the allowances count it as, for alcohol and tobacco.
  final String? kind;

  /// The wider trait it is a case of: meat is food.
  final ItemTrait? implies;

  static final _byName = {for (final trait in values) trait.json: trait};

  static ItemTrait? fromJson(String name) => _byName[name];
}

/// [traits] with every wider trait they are cases of.
Set<ItemTrait> withImplied(Iterable<ItemTrait> traits) => {
  for (final trait in traits)
    for (ItemTrait? t = trait; t != null; t = t.implies) t,
};

/// Reads how likely an item has each trait, such as a trained model.
abstract interface class TraitModel {
  /// The traits [text], folded by `foldText`, most likely has.
  Set<ItemTrait> traits(String text);

  /// The traits it is sure [text] doesn't have: that an orange scarf is no fruit.
  Set<ItemTrait> ruledOut(String text);
}
