import '../../models/product.dart';
import 'item_text.dart';
import 'net_content.dart';

const _liquidWords = [
  'liquid', 'gel', 'shampoo', 'conditioner', 'shower gel', 'body wash', 'soap', 'hand wash', 'sanitiser', 'sanitizer', //
  'lotion', 'cream', 'moisturiser', 'moisturizer', 'serum', 'toner', 'cleanser', 'micellar', 'makeup remover',
  'sunscreen', 'sun cream', 'suncream', 'after sun', 'perfume', 'cologne', 'eau de parfum', 'eau de toilette', 'fragrance',
  'toothpaste', 'mouthwash', 'deodorant', 'spray', 'aerosol', 'hairspray', 'hair spray', 'mousse', 'foundation', 'mascara',
  'lip gloss', 'nail polish', 'contact lens solution', 'saline', 'eye drops',
  'water', 'juice', 'drink', 'soda', 'milk', 'yoghurt', 'yogurt', 'smoothie', 'syrup', 'honey', 'jam', 'sauce', 'oil', 'vinegar',
  'wine', 'beer', 'spirits', 'whisky', 'whiskey', 'vodka', 'gin', 'rum', 'liqueur', 'champagne',
];

/// Containers named after what they hold, usually packed empty.
const _emptyContainerWords = ['water bottle', 'drink bottle', 'flask', 'thermos', 'toiletry bag', 'wash bag'];

/// Liquids, gels, pastes and sprays: anything with a volume, a pack size in millilitres, or a name that says so.
bool isLiquid(Product product) {
  if (product.volumeMl != null || parseNetContent(product.netContent)?.ml != null) return true;
  final text = itemText(product);
  return hasKeyword(text, _liquidWords) && !hasKeyword(text, _emptyContainerWords);
}

/// One unit's volume in millilitres: as entered, else from the pack size.
double? liquidMl(Product product) => product.volumeMl ?? parseNetContent(product.netContent)?.ml?.toDouble();
