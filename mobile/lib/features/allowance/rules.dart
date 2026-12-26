import 'dart:math';

import '../../models/luggage.dart';
import '../../models/product.dart';
import '../customs/advisor.dart';
import 'item_text.dart';
import 'liquids.dart';

/// The per-container limit for liquids in cabin bags at most airports.
const liquidContainerMl = 100;

/// All of a traveller's cabin liquids must fit one resealable clear bag of this size.
const liquidsBagMl = 1000;

const _spareBatteryWords = [
  'power bank',
  'powerbank',
  'battery pack',
  'spare battery',
  'lithium battery',
  'e-cigarette',
  'vape',
  'vaporizer',
];
const _deviceWords = [
  'laptop', 'macbook', 'chromebook', 'tablet', 'ipad', 'phone', 'iphone', 'smartphone', 'camera', 'gopro', 'e-reader', 'kindle', //
  'drone', 'smartwatch', 'nintendo switch', 'console',
];

/// Accessories named after a device, which hold no battery themselves.
const _accessoryWords = [
  'charger', 'cable', 'case', 'cover', 'sleeve', 'adapter', 'adaptor', 'stand', 'holder', 'mount', 'strap', 'screen protector', //
];
const _lighterWords = ['lighter', 'matches'];
const _bladeWords = ['knife', 'pocket knife', 'penknife', 'multitool', 'multi-tool', 'box cutter', 'razor blade', 'blades', 'corkscrew'];
const _toolWords = ['screwdriver', 'hammer', 'wrench', 'pliers', 'drill', 'tool kit', 'toolkit'];
const _scissorsWords = ['scissors'];

bool _matches(Product product, List<String> words) => hasKeyword(itemText(product), words);

enum RuleFindingId {
  liquidTooBig('liquid-too-big'),
  liquidUnknownSize('liquid-unknown-size'),
  liquidsBag('liquids-bag'),
  batteryChecked('battery-checked'),
  deviceChecked('device-checked'),
  lighterChecked('lighter-checked'),
  sharpCabin('sharp-cabin'),
  scissorsCabin('scissors-cabin');

  const RuleFindingId(this.id);

  /// The id the TypeScript app used.
  final String id;
}

enum RuleLevel { error, warning, info }

class RuleFinding {
  const RuleFinding({required this.id, required this.level, required this.title, required this.detail, required this.productIds});

  final RuleFindingId id;
  final RuleLevel level;
  final String title;
  final String detail;
  final List<String> productIds;

  @override
  String toString() => 'RuleFinding(${id.id}, ${level.name}, $title, $productIds)';
}

List<String> _ids(List<Product> products) => [for (final p in products) p.id];
String _names(List<Product> products) => products.map((p) => p.name).join(', ');

/// What airport security and airlines are likely to object to, from what is
/// in the bag. A cabin bag is checked for liquids and sharp objects, a checked
/// bag for batteries and lighters. Nothing is checked until the bag's kind is known.
List<RuleFinding> checkBagRules(Luggage luggage) {
  final findings = <RuleFinding>[];
  final products = luggage.products;

  if (luggage.kind == LuggageKind.cabin) {
    final liquids = products.where(isLiquid).toList();
    final tooBig = liquids.where((p) => (liquidMl(p) ?? 0) > liquidContainerMl).toList();
    final unknown = liquids.where((p) => liquidMl(p) == null).toList();
    if (tooBig.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.liquidTooBig,
          level: RuleLevel.error,
          title: 'Over $liquidContainerMl ml: ${_names(tooBig)}',
          detail:
              'Most airports stop liquids, gels and pastes in containers over $liquidContainerMl ml at security. Move them to a checked '
              'bag or bring travel sizes. Medicines and baby food are exempt.',
          productIds: _ids(tooBig),
        ),
      );
    }
    if (unknown.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.liquidUnknownSize,
          level: RuleLevel.warning,
          title: 'Check the size: ${_names(unknown)}',
          detail: 'Each container must hold $liquidContainerMl ml or less. Add the volume to an item to check it here.',
          productIds: _ids(unknown),
        ),
      );
    }
    final totalMl = liquids.fold<double>(0, (sum, p) => sum + min(liquidMl(p) ?? 0, liquidContainerMl.toDouble()) * p.quantity);
    if (liquids.isNotEmpty) {
      final overBag = totalMl > liquidsBagMl;
      findings.add(
        RuleFinding(
          id: RuleFindingId.liquidsBag,
          level: overBag ? RuleLevel.warning : RuleLevel.info,
          title: overBag ? 'About ${_ml(totalMl)} ml of liquids: more than one 1-litre bag' : 'Pack liquids in one clear 1-litre bag',
          detail:
              'Take the bag out at security. Some airports with newer scanners allow more and let it stay in the bag; check yours '
              'before you fly.',
          productIds: _ids(liquids),
        ),
      );
    }

    final blades = products.where((p) => _matches(p, _bladeWords) || _matches(p, _toolWords)).toList();
    if (blades.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.sharpCabin,
          level: RuleLevel.error,
          title: 'Not allowed in the cabin: ${_names(blades)}',
          detail: 'Knives, blades and tools are taken away at security. Pack them in a checked bag.',
          productIds: _ids(blades),
        ),
      );
    }
    final scissors = products.where((p) => _matches(p, _scissorsWords)).toList();
    if (scissors.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.scissorsCabin,
          level: RuleLevel.warning,
          title: 'Scissors: ${_names(scissors)}',
          detail: 'Allowed in the cabin only with blades shorter than 6 cm in Europe (10 cm from the pivot in the US).',
          productIds: _ids(scissors),
        ),
      );
    }
  }

  if (luggage.kind == LuggageKind.checked) {
    final spares = products.where((p) => _matches(p, _spareBatteryWords)).toList();
    if (spares.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.batteryChecked,
          level: RuleLevel.error,
          title: 'Not allowed in checked bags: ${_names(spares)}',
          detail:
              'Power banks, spare lithium batteries and e-cigarettes must travel in the cabin. Up to 100 Wh needs no approval; 100 to '
              "160 Wh needs the airline's. Many airlines no longer let you use a power bank on board.",
          productIds: _ids(spares),
        ),
      );
    }
    final devices = products.where((p) => !spares.contains(p) && _matches(p, _deviceWords) && !_matches(p, _accessoryWords)).toList();
    if (devices.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.deviceChecked,
          level: RuleLevel.warning,
          title: 'Battery devices in the hold: ${_names(devices)}',
          detail:
              'Airlines ask you to carry laptops, phones and cameras in the cabin. If they go in the hold, switch them fully off and pad '
              'them against damage.',
          productIds: _ids(devices),
        ),
      );
    }
    final lighters = products.where((p) => _matches(p, _lighterWords)).toList();
    if (lighters.isNotEmpty) {
      findings.add(
        RuleFinding(
          id: RuleFindingId.lighterChecked,
          level: RuleLevel.error,
          title: 'Not allowed in checked bags: ${_names(lighters)}',
          detail: 'Lighters and matches are banned from the hold. You may carry one small lighter or one book of matches on you.',
          productIds: _ids(lighters),
        ),
      );
    }
  }

  return findings;
}

/// A volume as JavaScript writes the number: `1100`, or `250.5`.
String _ml(double ml) => ml == ml.roundToDouble() ? ml.round().toString() : ml.toString();

/// Short labels for the item list, by finding. The bag-wide liquids reminder has none.
const _itemTags = {
  RuleFindingId.liquidTooBig: ProductCustomsTag(id: 'rule-liquid-too-big', label: 'Over 100 ml', color: CustomsTagColor.error),
  RuleFindingId.liquidUnknownSize: ProductCustomsTag(id: 'rule-liquid-size', label: 'Liquid: check size', color: CustomsTagColor.warning),
  RuleFindingId.batteryChecked: ProductCustomsTag(id: 'rule-battery', label: 'Cabin only', color: CustomsTagColor.error),
  RuleFindingId.deviceChecked: ProductCustomsTag(id: 'rule-device', label: 'Better in cabin', color: CustomsTagColor.warning),
  RuleFindingId.lighterChecked: ProductCustomsTag(id: 'rule-lighter', label: 'Not in the hold', color: CustomsTagColor.error),
  RuleFindingId.sharpCabin: ProductCustomsTag(id: 'rule-sharp', label: 'Not in the cabin', color: CustomsTagColor.error),
  RuleFindingId.scissorsCabin: ProductCustomsTag(id: 'rule-scissors', label: 'Blade length', color: CustomsTagColor.warning),
};

/// The findings that concern each item, as chips for the item list.
Map<String, List<ProductCustomsTag>> ruleTagsByProduct(List<RuleFinding> findings) {
  final map = <String, List<ProductCustomsTag>>{};
  for (final finding in findings) {
    final tag = _itemTags[finding.id];
    if (tag == null) continue;
    for (final id in finding.productIds) {
      (map[id] ??= []).add(tag);
    }
  }
  return map;
}
