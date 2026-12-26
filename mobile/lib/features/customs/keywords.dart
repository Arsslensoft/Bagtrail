/// Finds what an item is from the words in its text. The categories are the
/// customs tags' own; the traits say more, for the rule files' advice.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../models/product.dart';
import 'traits.dart';

final _marks = RegExp(r'[\u0300-\u036f]');

/// [text] in lower case without accents: "Moët" as "moet".
String foldText(String text) => unorm.nfkd(text.toLowerCase()).replaceAll(_marks, '');

/// The text an item is read from: its name, brand and description.
String itemText(Product product) =>
    foldText([product.name, product.brand, product.description].where((part) => part != null && part.isNotEmpty).join(' '));

/// Each keyword list's pattern, compiled on first use. The lists are
/// constants, so a list is the same object on every call.
final _keywordPatterns = Map<List<String>, RegExp>.identity();

/// Finds any of [keywords] as whole words, or in a simple plural ("bottles",
/// "boxes", "batteries"): "port" finds "Port wine" but not "Passport", and
/// "gin" finds "2 bottles of gin" but not "Charging cable".
RegExp _keywordPattern(List<String> keywords) => _keywordPatterns.putIfAbsent(keywords, () {
  final words = [
    for (final keyword in keywords) ...[
      '${RegExp.escape(keyword)}(?:s|es)?',
      if (keyword.endsWith('y')) '${RegExp.escape(keyword.substring(0, keyword.length - 1))}ies',
    ],
  ];
  return RegExp('\\b(?:${words.join('|')})\\b');
});

/// The keywords of each customs category, named as the full check and Apple
/// Intelligence name them. The keyword rules find an item's categories with
/// them, both for its tags and for the basic check's advice.
const _categoryKeywords = <String, List<String>>{
  'medicine': [
    // Generic descriptors
    'medicine', 'medication', 'prescription', 'drug', 'pill', 'pills',
    'insulin', 'syringe', 'antibiotic', 'antihistamine', 'antifungal',
    'antiviral', 'antiseptic', 'antiparasitic', 'antimalarial',
    'paracetamol', 'ibuprofen', 'aspirin', 'panadol', 'tylenol', 'advil',
    'nurofen', 'amoxicillin', 'metformin', 'vitamin', 'supplement', 'probiotic',
    'capsule', 'tablet', 'syrup', 'inhaler', 'epipen', 'epinephrine',
    'vaccine', 'melatonin', 'contraceptive', 'anticoagulant', 'steroid',
    'cortisone', 'codeine', 'morphine', 'tramadol', 'valium', 'xanax',
    'salbutamol', 'thyroxine', 'omeprazole', 'medicated', 'ointment', 'topical',
    // Dermatological / topical treatments
    'differin', 'adapalene', 'tretinoin', 'retin-a', 'retinoid', 'retinol',
    'isotretinoin', 'accutane', 'roaccutane', 'benzoyl', 'clindamycin',
    'doxycycline', 'minocycline', 'hydrocortisone', 'betamethasone',
    'fluticasone', 'mometasone', 'triamcinolone', 'tacrolimus',
    'minoxidil', 'finasteride', 'azelaic', 'niacinamide cream', 'salicylic',
    'acne treatment', 'anti-acne', 'rosacea', 'eczema', 'psoriasis',
    'dermatological', 'dermatology', 'medicated gel', 'medicated cream',
    // Common Rx drug brands
    'ritalin', 'adderall', 'concerta', 'vyvanse', 'strattera',
    'zoloft', 'prozac', 'lexapro', 'paxil', 'celexa', 'effexor',
    'wellbutrin', 'abilify', 'seroquel', 'risperdal', 'lamictal', 'depakote',
    'lyrica', 'gabapentin', 'pregabalin', 'diazepam', 'lorazepam',
    'warfarin', 'heparin', 'eliquis', 'xarelto',
    // Dosage/form hints
    'drops', 'nasal spray', 'eye drop', 'ear drop', 'patch', 'lozenge',
  ],
  'biosecurity': [
    // Animal products
    'food', 'snack', 'meal', 'meat', 'beef', 'pork', 'chicken', 'seafood',
    'fish', 'salmon', 'tuna', 'shrimp', 'prawn', 'lamb', 'turkey', 'duck',
    'cheese', 'dairy', 'egg', 'eggs', 'honey', 'royal jelly', 'bee pollen',
    'propolis', 'beeswax', 'bee product',
    // Fruit & vegetables
    'fruit', 'apple', 'orange', 'mango', 'banana', 'berry', 'berries',
    'grape', 'lemon', 'lime', 'avocado', 'tomato', 'potato', 'onion',
    'garlic', 'ginger', 'pepper', 'chili', 'chilli', 'vegetable',
    // Grains, pulses, legumes
    'couscous', 'semolina', 'quinoa', 'bulgur', 'millet', 'barley',
    'oat', 'oats', 'oatmeal', 'wheat', 'grain', 'lentil', 'lentils',
    'chickpea', 'chickpeas', 'legume', 'bean', 'beans', 'pea', 'peas',
    'farro', 'spelt', 'sorghum', 'amaranth', 'teff',
    // Processed / packaged food
    'seed', 'seeds', 'plant', 'herb', 'herbs', 'spice', 'spices',
    'wood', 'chocolate', 'candy', 'sweets', 'coffee', 'tea', 'nuts',
    'nut butter', 'peanut butter', 'almond', 'cashew', 'pistachio',
    'dried fruit', 'raisins', 'dates', 'jerky', 'jam', 'sauce', 'soup',
    'cereal', 'biscuit', 'cookie', 'cookies', 'flour', 'rice', 'pasta',
    'noodle', 'noodles', 'bread', 'cracker', 'crackers', 'granola',
    'trail mix', 'olive', 'olives', 'truffle', 'mushroom', 'mushrooms',
    'dried', 'smoked', 'cured', 'salami', 'sausage', 'prosciutto', 'pesto',
    'tahini', 'hummus', 'pickle', 'pickled', 'fermented', 'kimchi',
    'sauerkraut', 'miso', 'tempeh', 'tofu', 'spread', 'condiment',
    'vinegar', 'syrup', 'molasses', 'treacle',
  ],
  'alcohol_tobacco': [
    'alcohol', 'wine', 'beer', 'whisky', 'whiskey', 'vodka', 'rum', //
    'cigarette', 'tobacco', 'vape', 'spirits', 'champagne', 'prosecco',
    'gin', 'tequila', 'mezcal', 'liqueur', 'brandy', 'cognac', 'bourbon',
    'port', 'mead', 'sake', 'cider', 'lager', 'stout', 'ale', 'craft beer',
    'e-cigarette', 'cigar', 'hookah', 'nicotine', 'shisha', 'absinthe',
    'schnapps', 'grappa', 'ouzo', 'sambuca', 'amaretto', 'baileys',
  ],
  'battery_electronics': [
    'battery', 'power bank', 'powerbank', 'lithium', 'drone', 'ebike', //
    'scooter', 'e-scooter', 'hoverboard', 'charger', 'portable charger',
    'headphone', 'earphone', 'earbuds', 'airpods', 'electric', 'macbook',
    'laptop', 'ipad', 'gaming console', 'segway', 'electric bike',
    'smartwatch', 'smart watch', 'kindle', 'e-reader',
  ],
  'high_value': [
    'watch', 'jewelry', 'jewellery', 'jewel', 'ring', 'necklace', 'bracelet', //
    'earring', 'laptop', 'camera', 'phone', 'iphone', 'tablet', 'luxury',
    'gold', 'silver', 'diamond', 'rolex', 'designer', 'handbag', 'purse',
    'sunglasses', 'fur', 'perfume', 'cologne', 'artwork', 'antique',
  ],
};

/// Keywords that name food or a medicine only in some phrases: "butter" is
/// food, "body butter" isn't, and "serum" is a medicine, "hair serum" isn't.
/// They count only in an item whose text has none of [_cosmeticWords], and
/// a food one only in an item that names no medicine either, so that
/// "Hydrocortisone cream" is a medicine and not food.
const _softKeywords = <String, List<String>>{
  'medicine': ['serum'],
  'biosecurity': ['cream', 'butter', 'milk', 'oil', 'jelly', 'yogurt', 'yoghurt'],
};

/// Words that make a soft keyword a cosmetic: "face cream", "hair oil",
/// "shower jelly". "Baby" isn't one, so "Baby milk" is still food.
const _cosmeticWords = [
  'face', 'hand', 'body', 'hair', 'lip', 'eye', 'skin', 'sun', 'shaving', //
  'shower', 'bath', 'cleansing', 'massage', 'lotion', 'soap', 'balm',
  'moisturiser', 'moisturizer', 'deodorant',
];

/// Brand and household names with a food word in them, taken out of an
/// item's text before its food keywords are looked for.
const _nonFoodPhrases = [
  'apple watch', 'apple airpods', 'apple pencil', 'apple tv', 'old spice', //
  'baby oil', 'tea towel', 'tea light', 'rice cooker', 'bean bag', 'ginger beer', 'ginger ale', 'lemon soda', 'fruit of the loom',
];

/// The customs categories the keyword rules find in [text], in the order
/// of [_categoryKeywords].
List<String> keywordCategories(String text) {
  final cosmetic = _keywordPattern(_cosmeticWords).hasMatch(text);
  final found = <String>[];
  for (final MapEntry(key: category, value: keywords) in _categoryKeywords.entries) {
    final food = category == 'biosecurity';
    if (food && _keywordPattern(_washing).hasMatch(text)) continue;
    final within = switch (category) {
      'biosecurity' => text.replaceAll(_keywordPattern(_nonFoodPhrases), ' '),
      'alcohol_tobacco' => _withoutSoftDrinks(text),
      _ => text,
    };
    // Medicines come before food in the table, so a food item knows by now
    // whether it names a medicine.
    final soft = cosmetic || (food && found.contains('medicine')) ? null : _softKeywords[category];
    if (_keywordPattern(keywords).hasMatch(within) || (soft != null && _keywordPattern(soft).hasMatch(within))) found.add(category);
  }
  return found;
}

/// Drinks and things with an alcohol word in them that hold none, taken out
/// of an item's text before its alcohol keywords are looked for.
const _softDrinkPhrases = [
  'ginger beer', 'ginger ale', 'root beer', 'wine glass', 'beer glass', 'beer mug', 'whisky glass', 'whiskey glass', 'wine opener', //
  'wine stopper', 'wine gum', 'wine vinegar', 'rum raisin', 'alcohol wipe', 'alcohol swab', 'alcohol pad', 'rubbing alcohol',
  'usb port', 'usb-c port', 'port hub', 'port charger', 'charging port', 'hdmi port', 'vin diesel',
];
final _alcoholFree = RegExp(r'\b(?:alcohol[- ]?free|non[- ]?alcoholic|sans alcool|alkoholfrei|sin alcohol|analcolic[ao]|0[.,]0 ?%)');

String _withoutSoftDrinks(String text) => _alcoholFree.hasMatch(text) ? '' : text.replaceAll(_keywordPattern(_softDrinkPhrases), ' ');

/// The words, brands and substances of each trait, without accents.
const _traitKeywords = <ItemTrait, List<String>>{
  ItemTrait.medAmphetamine: [
    'amphetamine', 'dexamphetamine', 'dextroamphetamine', 'methamphetamine', 'adderall', 'dexedrine', 'zenzedi', 'evekeo', 'mydayis', //
    'desoxyn', 'attentin',
  ],
  ItemTrait.medNarcotic: [
    'morphine', 'codeine', 'oxycodone', 'oxycontin', 'percocet', 'fentanyl', 'tramadol', 'ultram', 'tapentadol', 'palexia', 'nucynta', //
    'hydrocodone', 'vicodin', 'hydromorphone', 'dilaudid', 'methadone', 'buprenorphine', 'subutex', 'suboxone', 'pethidine', 'opium',
    'co-codamol', 'cocodamol', 'solpadeine', 'nurofen plus', 'lisdexamfetamine', 'lisdexamphetamine', 'vyvanse', 'elvanse',
    'dihydrocodeine', 'skenan', 'acupan', 'lamaline', 'opioid', 'narcotic',
  ],
  ItemTrait.medPseudoephedrine: ['pseudoephedrine', 'sudafed', 'ephedrine', 'actifed', 'claritin-d', 'zyrtec-d', 'rhinadvil', 'dolirhume'],
  ItemTrait.medPsychotropic: [
    'diazepam', 'valium', 'alprazolam', 'xanax', 'lorazepam', 'ativan', 'temesta', 'clonazepam', 'rivotril', 'klonopin', 'bromazepam', //
    'lexomil', 'oxazepam', 'temazepam', 'nitrazepam', 'midazolam', 'zolpidem', 'ambien', 'stilnox', 'zopiclone', 'imovane', 'eszopiclone',
    'methylphenidate', 'ritalin', 'ritaline', 'concerta', 'phenobarbital', 'phentermine', 'modafinil', 'benzodiazepine', 'ketamine',
  ],
  ItemTrait.medHerbal: [
    'herbal remedy',
    'herbal medicine',
    'traditional medicine',
    'chinese medicine',
    'ginseng',
    'ayurvedic',
    'homeopathic',
  ],
  ItemTrait.cannabis: ['cannabis', 'cbd', 'thc', 'marijuana', 'hashish', 'hemp oil', 'cannabidiol', 'weed gummies'],
  ItemTrait.meat: [
    'meat',
    'beef',
    'pork',
    'chicken',
    'lamb',
    'mutton',
    'turkey',
    'duck',
    'venison',
    'goat meat',
    'jerky',
    'biltong',
    'salami',
    'sausage', //
    'ham', 'bacon', 'prosciutto', 'chorizo', 'merguez', 'pastrami', 'kabanos', 'pate', 'foie gras', 'saucisson', 'saucisse', 'jambon',
    'viande', 'charcuterie', 'mortadella', 'bresaola', 'jamon', 'salchichon', 'wurst', 'pepperoni', 'corned beef', 'spam', 'kaddid',
    'poulet', 'pollo', 'carne',
  ],
  ItemTrait.dairy: [
    'cheese', 'dairy', 'yogurt', 'yoghurt', 'milk powder', 'powdered milk', 'fromage', 'queso', 'formaggio', 'kase', 'parmesan', //
    'parmigiano', 'mozzarella', 'cheddar', 'manchego', 'camembert', 'brie', 'gouda', 'feta', 'halloumi', 'roquefort', 'ghee', 'butter milk',
  ],
  ItemTrait.fish: [
    'fish',
    'salmon',
    'tuna',
    'shrimp',
    'prawn',
    'seafood',
    'sardine',
    'anchovy',
    'cod',
    'mackerel',
    'oyster',
    'mussel',
    'crab',
    'lobster', //
    'octopus', 'squid', 'bottarga', 'poisson', 'thon', 'saumon',
  ],
  ItemTrait.caviar: ['caviar', 'sturgeon'],
  ItemTrait.egg: ['egg', 'eggs', 'oeuf'],
  ItemTrait.honey: ['honey', 'miel', 'honig', 'royal jelly', 'propolis', 'bee pollen', 'honeycomb', 'beeswax'],
  ItemTrait.fruitVeg: [
    'fruit',
    'vegetable',
    'apple',
    'orange',
    'mango',
    'banana',
    'grape',
    'lemon',
    'lime',
    'avocado',
    'tomato',
    'potato',
    'onion',
    'garlic', //
    'ginger', 'chilli', 'berry', 'berries', 'peach', 'pear', 'pineapple', 'papaya', 'guava', 'fig', 'pomegranate', 'legume', 'citron',
  ],
  ItemTrait.plant: [
    'seed', 'seeds', 'plant', 'seedling', 'bulb', 'cutting', 'flower', 'bouquet', 'soil', 'compost', 'cactus', 'succulent', 'bonsai', //
    'straw hat', 'corn dolly', 'potpourri',
  ],
  ItemTrait.wood: ['wood', 'wooden', 'bamboo', 'driftwood', 'wood carving', 'rattan', 'wicker'],
  ItemTrait.palm: ['palm leaf', 'palm leaves', 'palm tree', 'palm basket'],
  ItemTrait.henna: ['henna', 'henne'],
  ItemTrait.betel: ['betel', 'paan', 'nasvar', 'naswar', 'areca nut', 'gutka'],
  ItemTrait.chewingGum: ['chewing gum', 'bubble gum', 'bubblegum', 'wrigley', 'hollywood gum', 'orbit gum', 'trident gum', 'mentos gum'],
  ItemTrait.outdoorGear: [
    'hiking boot', 'walking boot', 'hiking shoe', 'football boot', 'golf shoe', 'golf club', 'tent', 'tent peg', 'trekking pole', //
    'fishing rod', 'fishing gear', 'waders', 'crampon', 'horse riding', 'bike', 'bicycle',
  ],
  ItemTrait.beer: [
    'beer', 'lager', 'stout', 'ale', 'ipa', 'pilsner', 'pilsener', 'craft beer', 'biere', 'bier', 'cerveza', 'birra', 'heineken', //
    'guinness', 'budweiser', 'carlsberg', 'stella artois', 'peroni', 'celtia', 'corona extra', 'leffe', 'kronenbourg',
  ],
  ItemTrait.cider: ['cider', 'perry', 'cidre', 'sidra', 'strongbow', 'magners', 'somersby', 'bulmers'],
  ItemTrait.wine: [
    'wine',
    'red wine',
    'white wine',
    'rose wine',
    'vin rouge',
    'vin blanc',
    'vino',
    'shiraz',
    'syrah',
    'merlot',
    'cabernet',
    'chardonnay', //
    'pinot noir', 'pinot grigio', 'pinot gris', 'sauvignon', 'rioja', 'bordeaux wine', 'chianti', 'malbec', 'riesling', 'tempranillo',
    'zinfandel', 'beaujolais', 'barolo', 'penfolds', 'cotes du rhone', 'saint-emilion', 'chablis', 'magon',
  ],
  ItemTrait.sparklingWine: [
    'champagne', 'prosecco', 'cava', 'cremant', 'sekt', 'sparkling wine', 'asti', 'lambrusco', 'moet', 'veuve clicquot', 'dom perignon', //
    'bollinger', 'laurent-perrier', 'taittinger',
  ],
  ItemTrait.fortifiedWine: [
    'port',
    'porto',
    'tawny',
    'sherry',
    'vermouth',
    'madeira wine',
    'marsala wine',
    'martini rosso',
    'martini bianco',
    'sandeman',
    'cinzano', //
    'pineau des charentes', 'muscat de',
  ],
  ItemTrait.spirits: [
    'whisky',
    'whiskey',
    'vodka',
    'gin',
    'rum',
    'rhum',
    'brandy',
    'tequila',
    'mezcal',
    'cognac',
    'armagnac',
    'calvados',
    'bourbon',
    'scotch', //
    'arak', 'raki', 'boukha', 'ouzo', 'sambuca', 'amaretto', 'baileys', 'liqueur', 'limoncello', 'absinthe', 'grappa', 'schnapps', 'pastis',
    'ricard', 'pernod', 'jagermeister', 'johnnie walker', 'jack daniel', 'jameson', 'chivas', 'glenfiddich', 'smirnoff', 'absolut',
    'bacardi', 'havana club', 'hennessy', 'remy martin', 'cointreau', 'campari', 'soju', 'baijiu', 'thibarine', 'pisco', 'cachaca',
    'spirits', 'eau de vie',
  ],
  ItemTrait.otherAlcohol: ['sake', 'hard seltzer', 'alcopop', 'white claw', 'smirnoff ice', 'mead', 'hard lemonade', 'premixed cocktail'],
  ItemTrait.cigarettes: [
    'cigarette', 'marlboro', 'lucky strike', 'gauloises', 'gitanes', 'dunhill', 'winston', 'camel blue', 'camel filters', 'pall mall', //
    'benson & hedges', 'rothmans', 'newport', 'mevius', 'sigaretten', 'cigarrillos',
  ],
  ItemTrait.cigarillos: ['cigarillo', 'cafe creme', 'mini cigar'],
  ItemTrait.cigars: ['cigar', 'cigare', 'habanos', 'cohiba', 'montecristo', 'partagas', 'romeo y julieta', 'puro'],
  ItemTrait.smokingTobacco: [
    'tobacco', 'rolling tobacco', 'pipe tobacco', 'shisha tobacco', 'hookah tobacco', 'golden virginia', 'amber leaf', 'drum tobacco', //
    'tabac', 'tabac a rouler', 'moassel', 'al fakher',
  ],
  ItemTrait.heatedTobacco: ['heated tobacco', 'heets', 'terea', 'iqos', 'neo sticks', 'glo sticks'],
  ItemTrait.vape: [
    'vape',
    'vaping',
    'vaporiser',
    'vaporizer',
    'e-cigarette',
    'ecigarette',
    'electronic cigarette',
    'cigarette electronique',
    'e-liquid', //
    'eliquid', 'vape juice', 'nicotine salt', 'elf bar', 'elfbar', 'lost mary', 'geek bar', 'juul', 'vuse', 'puff bar',
  ],
  ItemTrait.shisha: ['shisha', 'hookah', 'chicha', 'narguile', 'moassel', 'al fakher'],
  ItemTrait.smokelessTobacco: ['snuff', 'chewing tobacco', 'dipping tobacco', 'tobacco snus', 'neffa'],
  ItemTrait.nicotinePouch: ['nicotine pouch', 'zyn', 'velo pouch', 'nicotine pouches', 'nordic spirit', 'snus'],
  ItemTrait.battery: ['power bank', 'powerbank', 'battery', 'lithium'],
  ItemTrait.phone: ['phone', 'iphone', 'smartphone', 'mobile phone', 'samsung galaxy', 'google pixel'],
  ItemTrait.drone: ['drone', 'dji mini', 'dji mavic', 'quadcopter', 'dji air'],
  ItemTrait.radio: ['walkie talkie', 'walkie-talkie', 'two-way radio', 'cb radio', 'satellite phone', 'satellite receiver', 'starlink'],
  ItemTrait.opticsGps: ['binocular', 'telescope', 'monocular', 'gps device', 'garmin gps', 'handheld gps', 'spotting scope'],
  ItemTrait.radarLaser: ['laser pointer', 'radar detector', 'speed camera detector', 'signal jammer'],
  ItemTrait.jewellery: ['jewellery', 'jewelry', 'necklace', 'bracelet', 'earring', 'diamond', 'gold ring', 'wedding ring', 'rolex'],
  ItemTrait.preciousMetal: ['gold bar', 'gold coin', 'silver bar', 'gold ingot', 'krugerrand', 'bullion', 'gemstone', 'rough diamond'],
  ItemTrait.cash: ['cash', 'banknote', 'bank note', 'travellers cheque', "traveller's cheque", "traveler's check", 'foreign currency'],
  ItemTrait.antique: ['antique', 'antiquity', 'artefact', 'artifact', 'old coins', 'fossil'],
  ItemTrait.weapon: [
    'gun',
    'pistol',
    'rifle',
    'ammunition',
    'airgun',
    'air rifle',
    'crossbow',
    'knuckleduster',
    'nunchaku',
    'handcuffs',
    'sword',
  ],
  ItemTrait.blade: ['flick knife', 'switchblade', 'butterfly knife', 'balisong', 'dagger', 'hunting knife', 'machete', 'combat knife'],
  ItemTrait.selfDefence: ['pepper spray', 'mace spray', 'cs gas', 'stun gun', 'taser', 'tear gas'],
  ItemTrait.fireworks: ['firework', 'firecracker', 'sparkler', 'flare gun', 'explosive'],
  ItemTrait.toyGun: ['toy gun', 'nerf', 'water pistol', 'airsoft', 'cap gun', 'bb gun'],
  ItemTrait.drugGear: ['bong', 'grinder for weed', 'hash pipe', 'weed grinder', 'rolling papers', 'crack pipe'],
  ItemTrait.gambling: ['poker chip', 'poker set', 'roulette', 'slot machine', 'casino chip'],
  ItemTrait.protectedSpecies: [
    'ivory',
    'tortoiseshell',
    'coral',
    'crocodile',
    'snakeskin',
    'python skin',
    'shahtoosh',
    'seahorse',
    'rhino horn',
  ],
  ItemTrait.usedClothes: ['second-hand clothes', 'second hand clothes', 'used clothes', 'friperie', 'thrifted clothes'],
};

/// Tobacco and spirits that say they are Cuban.
final _cuban = RegExp(r'\b(?:cuban?|habanos|havana club|cohiba|hecho en cuba)\b');

/// Words of a trait that mean something else beside these: a knife block is
/// no weapon, and "apple" in a gadget's name is no fruit.
const _exceptIn = <ItemTrait, List<String>>{
  ItemTrait.meat: ['chicken soup for the soul', 'duck tape', 'duck down', 'hot dog toy', 'lamb wool', 'hamlet', 'vegan', 'plant-based'],
  ItemTrait.fish: ['fish oil', 'fishing', 'cod liver oil', 'goldfish toy'],
  ItemTrait.fruitVeg: [
    'apple watch', 'apple airpods', 'apple pencil', 'apple tv', 'lime green', 'fruit of the loom', 'apple macbook', 'apple ipad', //
    'orange juice', 'apple juice', 'fruit juice', 'ginger beer', 'ginger ale', 'lemon soda', 'apple cider', 'fruit cake',
  ],
  ItemTrait.plant: ['plant-based', 'light bulb', 'flower dress', 'flower print', 'poppy seed', 'sesame seed', 'chia seed', 'plant pot'],
  ItemTrait.wood: ['wood comb', 'sandalwood', 'hollywood', 'woodland'],
  ItemTrait.phone: ['phone charger', 'phone case', 'phone cable', 'phone holder', 'phone pouch', 'phone stand', 'headphone'],
  ItemTrait.weapon: [
    'toy gun',
    'nerf gun',
    'glue gun',
    'massage gun',
    'water gun',
    'heat gun',
    'stun gun',
    'flare gun',
    'cap gun',
    'bb gun',
  ],
  ItemTrait.protectedSpecies: ['ivory white', 'coral pink', 'coral dress', 'ivory dress'],
  ItemTrait.smokingTobacco: ['heated tobacco', 'chewing tobacco', 'dipping tobacco', 'tobacco vanille', 'tobacco snus'],
  ItemTrait.spirits: ['smirnoff ice', 'gin glass', 'nordic spirit', 'white spirit', 'methylated spirit'],
  ItemTrait.cigarettes: ['e-cigarette', 'electronic cigarette', 'cigarette electronique', 'cigarette lighter', 'cigarette case'],
  ItemTrait.cigars: ['cigar cutter', 'cigar case', 'mini cigar'],
  ItemTrait.battery: ['battery case', 'battery charger'],
  ItemTrait.cash: ['cash box', 'cashmere'],
  ItemTrait.egg: ['egg cup', 'eggshell', 'egg timer'],
};

const _drinks = {
  ItemTrait.beer, ItemTrait.cider, ItemTrait.wine, ItemTrait.sparklingWine, ItemTrait.fortifiedWine, ItemTrait.spirits, //
  ItemTrait.otherAlcohol,
};

/// The general trait of a customs category, for items whose words name the
/// category and nothing finer.
const _categoryTraits = {'medicine': ItemTrait.medicine, 'biosecurity': ItemTrait.food, 'battery_electronics': ItemTrait.battery};

/// The traits the words of [text], folded by [foldText], name.
Set<ItemTrait> keywordTraits(String text) {
  final found = <ItemTrait>{};
  final sober = _withoutSoftDrinks(text);
  final categories = keywordCategories(text);
  for (final MapEntry(key: trait, value: keywords) in _traitKeywords.entries) {
    var within = _drinks.contains(trait) ? sober : text;
    if (_exceptIn[trait] case final phrases?) within = within.replaceAll(_keywordPattern(phrases), ' ');
    // A cosmetic with a food word in it is no food: "honey shampoo".
    if (trait.category == 'biosecurity' && _keywordPattern(_washing).hasMatch(text)) continue;
    if (_keywordPattern(keywords).hasMatch(within)) found.add(trait);
  }
  for (final category in categories) {
    final general = _categoryTraits[category];
    // "Wooden spoon" is wood, not food.
    if (general != null && !found.any((trait) => trait.category == category)) found.add(general);
  }
  // Sparkling and fortified wines are often called wine too.
  if (found.contains(ItemTrait.sparklingWine) || found.contains(ItemTrait.fortifiedWine)) found.remove(ItemTrait.wine);
  if (found.any((trait) => trait.topic == 'alcohol' || trait.topic == 'tobacco') && _cuban.hasMatch(text)) found.add(ItemTrait.cuban);
  return found;
}

/// Toiletries, whose food words are scents.
const _washing = ['shampoo', 'conditioner', 'shower gel', 'soap', 'lotion', 'body wash', 'candle', 'perfume', 'lip balm', 'body butter'];
