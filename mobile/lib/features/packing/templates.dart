/// Ready-made packing templates, free for everyone. Names follow the snap to
/// add common items where they overlap, so a list item and an item added by
/// photo match.
library;

import '../../utils/item_match.dart';
import 'types.dart';

const _documents = PackingCategory.documents;
const _clothing = PackingCategory.clothing;
const _toiletries = PackingCategory.toiletries;
const _health = PackingCategory.health;
const _electronics = PackingCategory.electronics;
const _gear = PackingCategory.gear;
const _kids = PackingCategory.kids;
const _other = PackingCategory.other;

typedef _Entry = (String name, PackingCategory category, int quantity);

PackingTemplate _template(String id, String name, List<_Entry> entries) => PackingTemplate(
  id: 'built-in:$id',
  name: name,
  items: [for (final (itemName, category, quantity) in entries) NewPackingItem(name: itemName, quantity: quantity, category: category)],
);

final builtInTemplates = <PackingTemplate>[
  _template('essentials', 'Essentials', [
    ('Passport', _documents, 1),
    ('Wallet', _documents, 1),
    ('Payment card', _documents, 1),
    ('Travel insurance details', _documents, 1),
    ('Phone charger', _electronics, 1),
    ('Power bank', _electronics, 1),
    ('Travel adapter', _electronics, 1),
    ('Headphones', _electronics, 1),
    ('Toothbrush', _toiletries, 1),
    ('Toothpaste', _toiletries, 1),
    ('Deodorant', _toiletries, 1),
    ('Everyday medicines', _health, 1),
    ('Underwear', _clothing, 5),
    ('Socks', _clothing, 5),
    ('T-shirt', _clothing, 4),
    ('Trousers', _clothing, 2),
    ('Jumper', _clothing, 1),
    ('Pyjamas', _clothing, 1),
    ('Trainers', _clothing, 1),
    ('Water bottle', _gear, 1),
  ]),
  _template('toiletries', 'Toiletries', [
    ('Toothbrush', _toiletries, 1),
    ('Toothpaste', _toiletries, 1),
    ('Deodorant', _toiletries, 1),
    ('Shampoo', _toiletries, 1),
    ('Shower gel', _toiletries, 1),
    ('Razor', _toiletries, 1),
    ('Hairbrush', _toiletries, 1),
    ('Moisturiser', _toiletries, 1),
    ('Lip balm', _toiletries, 1),
    ('Nail clippers', _toiletries, 1),
    ('Clear bag for liquids', _toiletries, 1),
  ]),
  _template('beach', 'Beach', [
    ('Swimsuit', _clothing, 2),
    ('Shorts', _clothing, 3),
    ('Sun hat', _clothing, 1),
    ('Sandals', _clothing, 1),
    ('Sunglasses', _gear, 1),
    ('Beach towel', _gear, 1),
    ('Beach bag', _gear, 1),
    ('Waterproof phone pouch', _electronics, 1),
    ('Sun cream', _toiletries, 1),
    ('After-sun', _toiletries, 1),
  ]),
  _template('cold', 'Cold weather', [
    ('Winter coat', _clothing, 1),
    ('Thermal base layer', _clothing, 2),
    ('Jumper', _clothing, 2),
    ('Warm socks', _clothing, 4),
    ('Woolly hat', _clothing, 1),
    ('Gloves', _clothing, 1),
    ('Scarf', _clothing, 1),
    ('Boots', _clothing, 1),
    ('Lip balm', _toiletries, 1),
    ('Hand cream', _toiletries, 1),
  ]),
  _template('city', 'City break', [
    ('Comfortable walking shoes', _clothing, 1),
    ('Light jacket', _clothing, 1),
    ('Smart outfit', _clothing, 1),
    ('Day bag', _gear, 1),
    ('Umbrella', _gear, 1),
    ('Water bottle', _gear, 1),
    ('Power bank', _electronics, 1),
  ]),
  _template('business', 'Business', [
    ('Suit', _clothing, 1),
    ('Shirt', _clothing, 3),
    ('Tie', _clothing, 1),
    ('Belt', _clothing, 1),
    ('Smart shoes', _clothing, 1),
    ('Laptop', _electronics, 1),
    ('Laptop charger', _electronics, 1),
    ('Business cards', _documents, 1),
    ('Notebook', _other, 1),
    ('Pen', _other, 1),
  ]),
  _template('hiking', 'Hiking', [
    ('Hiking boots', _clothing, 1),
    ('Hiking socks', _clothing, 3),
    ('Rain jacket', _clothing, 1),
    ('Fleece', _clothing, 1),
    ('Quick-dry trousers', _clothing, 2),
    ('Daypack', _gear, 1),
    ('Water bottle', _gear, 1),
    ('Head torch', _gear, 1),
    ('First aid kit', _health, 1),
    ('Insect repellent', _health, 1),
    ('Sun cream', _toiletries, 1),
  ]),
  _template('ski', 'Skiing', [
    ('Ski jacket', _clothing, 1),
    ('Ski trousers', _clothing, 1),
    ('Thermal base layer', _clothing, 2),
    ('Ski socks', _clothing, 3),
    ('Ski gloves', _clothing, 1),
    ('Neck warmer', _clothing, 1),
    ('Goggles', _gear, 1),
    ('Helmet', _gear, 1),
    ('Hand warmers', _gear, 1),
    ('Sun cream', _toiletries, 1),
    ('Lip balm', _toiletries, 1),
  ]),
  _template('baby', 'Baby & toddler', [
    ('Nappies', _kids, 20),
    ('Baby wipes', _kids, 1),
    ('Changing mat', _kids, 1),
    ('Baby bottle', _kids, 2),
    ('Formula or snacks', _kids, 1),
    ('Dummy', _kids, 1),
    ('Bib', _kids, 4),
    ('Baby clothes', _kids, 6),
    ('Sleepsuit', _kids, 3),
    ('Favourite toy', _kids, 1),
    ('Baby carrier', _kids, 1),
    ("Children's paracetamol", _health, 1),
  ]),
  _template('flight', 'Long flight', [
    ('Neck pillow', _gear, 1),
    ('Eye mask', _gear, 1),
    ('Earplugs', _gear, 1),
    ('Compression socks', _clothing, 1),
    ('Change of clothes', _clothing, 1),
    ('Headphones', _electronics, 1),
    ('Snacks', _other, 1),
    ('Empty water bottle', _gear, 1),
    ('Lip balm', _toiletries, 1),
    ('Pen for arrival forms', _documents, 1),
  ]),
];

/// The section of every item in the built-in templates, by [nameKey].
final _known = <String, PackingCategory>{
  for (final template in builtInTemplates)
    for (final item in template.items) nameKey(item.name): item.category,
};

/// Checked in order on the name's [nameKey] (plural "s" gone): "baby sun
/// cream" is for the kids, "paracetamol tablets" is health, not tech.
final _keywords = <(PackingCategory, RegExp)>[
  (_kids, RegExp(r'\b(baby|babie|toddler|child|children|kid|nappie|nappy|diaper|dummy|pacifier|bib|formula|pushchair|stroller|buggy)\b')),
  (_documents, RegExp(r'\b(passport|visa|ticket|boarding|wallet|card|cash|money|licen[cs]e|insurance|itinerary|id)\b')),
  (
    _health,
    RegExp(
      r'\b(medicine|medication|pill|plaster|bandage|first aid|paracetamol|ibuprofen|vitamin|inhaler|prescription|sanitiser|sanitizer|repellent|contact lense?)\b',
    ),
  ),
  (
    _electronics,
    RegExp(
      r'\b(charger|cable|adapter|adaptor|power bank|phone|laptop|tablet|ipad|headphone|earbud|airpod|camera|kindle|e reader|battery|batterie|plug|usb)\b',
    ),
  ),
  (
    _toiletries,
    RegExp(
      r'\b(toothbrush|toothpaste|tooth|shampoo|conditioner|soap|shower gel|deodorant|razor|hairbrush|brush|comb|lotion|cream|moisturiser|moisturizer|perfume|makeup|make up|lip balm|lipstick|floss|tampon|sunscreen|sun screen|after sun|nail clipper)\b',
    ),
  ),
  (
    _clothing,
    RegExp(
      r'\b(shirt|t shirt|top|trouser|jean|short|skirt|dress|sock|underwear|pant|bra|jumper|sweater|hoodie|cardigan|jacket|coat|pyjama|swimsuit|swim short|bikini|shoe|trainer|sandal|boot|hat|cap|scarf|glove|belt|tie|suit|legging|fleece)\b',
    ),
  ),
  (
    _gear,
    RegExp(
      r'\b(umbrella|bottle|towel|bag|backpack|rucksack|torch|lock|pillow|eye mask|earplug|guide|book|sunglasse|goggle|helmet|tent|sleeping bag)\b',
    ),
  ),
];

/// The section a typed or scanned item most likely belongs in.
PackingCategory guessCategory(String name) {
  final key = nameKey(name);
  final known = _known[key];
  if (known != null) return known;
  for (final (category, pattern) in _keywords) {
    if (pattern.hasMatch(key)) return category;
  }
  return PackingCategory.other;
}

final _leadingCount = RegExp(r'^(\d{1,2})\s*[x×]?\s+(.+)$', caseSensitive: false);
final _trailingCount = RegExp(r'^(.+?)\s*[x×]\s*(\d{1,2})$', caseSensitive: false);

/// "3 socks", "socks x3" or "Socks ×3" as a name and a quantity.
({String name, int quantity})? parseItemInput(String text) {
  final t = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t.isEmpty) return null;
  if (_leadingCount.firstMatch(t) case final leading?) {
    return (name: leading[2]!, quantity: _atLeastOne(leading[1]!));
  }
  if (_trailingCount.firstMatch(t) case final trailing?) {
    return (name: trailing[1]!, quantity: _atLeastOne(trailing[2]!));
  }
  return (name: t, quantity: 1);
}

int _atLeastOne(String digits) {
  final n = int.parse(digits);
  return n < 1 ? 1 : n;
}
