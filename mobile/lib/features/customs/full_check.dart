/// The customs check of a trip, worked out on the phone: what each item is
/// (item_reader.dart), the destination's allowances (duty_free.dart) and its
/// rules on what may be brought in (rules.dart). It writes no advice of its
/// own about a country: a rule shows as its official page puts it.
library;

import 'package:collection/collection.dart';

import '../../models/product.dart';
import 'advisor.dart';
import 'duty_free.dart';
import 'item_reader.dart';
import 'rates.dart';
import 'rules.dart';

/// What the check found, with items by name.
class FullCheck {
  const FullCheck({
    required this.summary,
    required this.recommendations,
    required this.allowance,
    required this.notice,
    required this.sources,
  });

  final String summary;
  final List<CustomsRecommendation> recommendations;
  final AllowanceCheck allowance;
  final String notice;
  final List<OfficialSource> sources;
}

/// General advice for the items of a customs category, where the
/// destination's rules say nothing about them or there are none.
typedef _General = ({String category, CustomsSeverity severity, String topic, String title, String action, String rationale});

const _general = <_General>[
  (
    category: 'medicine',
    severity: CustomsSeverity.high,
    topic: 'medicine',
    title: 'Review medicine restrictions',
    action: 'Carry prescription labels and a doctor note for controlled medicines.',
    rationale: 'Some countries require proof for prescription or injectable medicines.',
  ),
  (
    category: 'biosecurity',
    severity: CustomsSeverity.high,
    topic: 'biosecurity',
    title: 'Prepare biosecurity declaration',
    action: 'Declare food, plant, wooden, and animal-origin products at arrival.',
    rationale: 'Agricultural and biosecurity rules are commonly enforced at customs.',
  ),
  (
    category: 'alcohol_tobacco',
    severity: CustomsSeverity.medium,
    topic: 'alcohol',
    title: 'Check duty-free alcohol and tobacco limits',
    action: 'Verify quantity limits and keep receipts for possible duty assessment.',
    rationale: 'Exceeding personal allowance can trigger duty and penalties.',
  ),
  (
    category: 'battery_electronics',
    severity: CustomsSeverity.medium,
    topic: 'electronics',
    title: 'Review battery and electronics controls',
    action: 'Check customs and airline limits for lithium batteries and drones.',
    rationale: 'High-capacity batteries and drones can require declarations or permits.',
  ),
  (
    category: 'high_value',
    severity: CustomsSeverity.low,
    topic: 'valuables',
    title: 'Keep proof of ownership for high-value goods',
    action: 'Carry purchase receipts or proof of prior ownership for expensive items.',
    rationale: 'Customs may ask for valuation to calculate duty on newly imported goods.',
  ),
];

/// The topics whose advice covers a category, so the general one isn't needed.
const _coveredBy = {
  'medicine': {'medicine'},
  'biosecurity': {'biosecurity'},
  'alcohol_tobacco': {'alcohol', 'tobacco'},
  'battery_electronics': {'electronics'},
  'high_value': {'valuables', 'cash'},
};

/// Whether an item's name says what it is. One scanned but never named
/// doesn't, and has to be checked by hand.
bool _named(Product product) {
  final name = product.name.trim().toLowerCase();
  return name.isNotEmpty && name != 'unknown item' && name != 'unknown product';
}

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// Checks [products] for an arrival in [region], which is null for a
/// destination with no rule file. [place] names the destination.
FullCheck checkCustoms({
  required Region? region,
  required AllowanceTrip trip,
  required String place,
  required List<Product> products,
  required ItemReader reader,
  Rates? rates,
}) {
  final items = [for (final (i, product) in products.indexed) (ref: 'i${i + 1}', product: product, facts: reader.read(product))];
  final names = {for (final item in items) item.ref: item.product.name};
  List<String> toNames(Iterable<String> refs) => {for (final ref in refs) names[ref]!}.toList();

  final found = checkAllowance(region, trip, [
    for (final (:ref, :product, :facts) in items)
      AllowanceItem(
        ref: ref,
        quantity: product.quantity,
        kind: facts.kind,
        abv: facts.abv,
        litresPerUnit: facts.litresPerUnit,
        countPerUnit: facts.countPerUnit,
        gramsPerUnit: facts.gramsPerUnit,
        millilitresPerUnit: facts.millilitresPerUnit,
        value: product.value ?? 0,
        currency: product.currency ?? '',
        boughtOnTrip: product.boughtOnTrip ?? false,
      ),
  ], convert: rates?.convert);
  final agency = region?.agency(trip.destination);

  if (found.status == 'domestic') {
    return FullCheck(
      summary: "This is a domestic flight, so there's no customs check on arrival.",
      recommendations: const [],
      allowance: found,
      notice: _notice(region, agency),
      sources: const [],
    );
  }

  final exempt = found.status == 'exempt';
  final over = {
    if (found.goods case final goods? when goods.status == 'over') 'goods': goods.counted,
    for (final section in const ['alcohol', 'tobacco'])
      if (found.groups?.where((g) => g.section == section && g.status == 'over') case final groups? when groups.isNotEmpty)
        section: [
          for (final group in groups) ...[for (final line in group.lines) ...line.items, ...?group.unmeasured],
        ],
  };

  final advice = <CustomsRecommendation>[];
  final topics = <String>{};
  final said = <String>{}; // The sections over their allowance that a rule speaks of.
  final origin = trip.origin.toUpperCase();
  for (final rule in region?.restrictions ?? const <Restriction>[]) {
    final when = rule.when;
    if (when == null || (exempt && !when.insideToo) || !when.fits(origin: origin, traveller: trip.traveller)) continue;
    final matching = [
      for (final item in items)
        if (when.traits.any(item.facts.traits.contains)) item,
    ];
    final sections = when.over.where(over.containsKey).toList();
    if (matching.isEmpty && sections.isEmpty) continue;
    final trait = when.traits.firstWhereOrNull((trait) => matching.any((item) => item.facts.traits.contains(trait)));
    final topic = trait?.topic ?? _sectionTopic[sections.first]!;
    said.addAll(sections);
    // Every topic the rule's items fall under, so none gets general advice as well.
    topics.addAll([
      topic,
      for (final item in matching)
        for (final t in when.traits)
          if (item.facts.traits.contains(t)) t.topic,
    ]);
    advice.add(
      CustomsRecommendation(
        severity: CustomsSeverity.fromJson(rule.severity),
        title: rule.title!,
        action: rule.text,
        rationale: 'From the official page, checked on ${region!.verifiedAt}.',
        relatedItems: toNames([for (final item in matching) item.ref, for (final section in sections) ...over[section]!]),
        sources: [rule.source],
        topic: topic,
      ),
    );
  }

  for (final MapEntry(key: section, value: refs) in over.entries) {
    if (said.contains(section)) continue;
    advice.add(
      CustomsRecommendation(
        severity: CustomsSeverity.high,
        title: 'Declare what is over the ${section == 'goods' ? 'duty-free' : section} allowance',
        action: 'You are over the allowance shown above. Declare these items on arrival and expect to pay duty and tax on them.',
        rationale: 'Going over an allowance without declaring it can mean a fine and losing the goods.',
        relatedItems: toNames(refs),
        topic: _sectionTopic[section],
      ),
    );
  }

  for (final general in _general) {
    // Inside a customs union only what the airline cares about is left.
    if (exempt && general.category != 'battery_electronics') continue;
    if (_coveredBy[general.category]!.any(topics.contains)) continue;
    final related = [
      for (final item in items)
        if (item.facts.categories.contains(general.category)) item.ref,
    ];
    if (related.isEmpty) continue;
    advice.add(
      CustomsRecommendation(
        severity: general.severity,
        title: general.title,
        action: general.action,
        rationale: general.rationale,
        relatedItems: toNames(related),
        topic: general.topic,
      ),
    );
  }

  final unnamed = [
    for (final item in items)
      if (!_named(item.product)) item.ref,
  ];
  if (unnamed.isNotEmpty) {
    advice.add(
      CustomsRecommendation(
        severity: CustomsSeverity.medium,
        title: 'Check ${_count(unnamed.length, 'item')} yourself',
        action: "These items have no name, so the check can't tell what they are. Name them and run it again, or declare them if unsure.",
        rationale: 'The check reads what an item is from its name.',
        relatedItems: {for (final name in toNames(unnamed)) name.trim().isEmpty ? 'An item with no name' : name}.toList(),
        topic: 'other',
      ),
    );
  }

  mergeSort(advice, compare: (a, b) => a.severity.index.compareTo(b.severity.index));
  final cited = {for (final rec in advice) ...?rec.sources, ...?found.sources};
  final checked = 'Checked ${_count(products.length, 'item')} for arrival in $place.';
  return FullCheck(
    summary: switch (advice.where((rec) => rec.severity == CustomsSeverity.high).length) {
      0 when advice.isEmpty => '$checked Nothing needs declaring by what the items are called.',
      0 => '$checked Nothing urgent, but see the notes below.',
      final n => '$checked ${_count(n, 'point')} need${n == 1 ? 's' : ''} your attention.',
    },
    recommendations: advice,
    allowance: _dated(found, rates).named(toNames),
    notice: _notice(region, agency),
    sources: [
      for (final source in region?.sources ?? const <RuleSource>[])
        if (cited.contains(source.id)) OfficialSource(id: source.id, title: source.title, url: source.url, language: source.language),
    ],
  );
}

const _sectionTopic = {'goods': 'valuables', 'alcohol': 'alcohol', 'tobacco': 'tobacco'};

/// [check], saying which day's rates its goods total was converted with.
AllowanceCheck _dated(AllowanceCheck check, Rates? rates) {
  final goods = check.goods;
  if (rates == null || goods == null || goods.counted.isEmpty) return check;
  return AllowanceCheck(
    status: check.status,
    region: check.region,
    regionName: check.regionName,
    goods: goods,
    groups: check.groups,
    uncovered: check.uncovered,
    assumptions: [...?check.assumptions, 'Other currencies are converted at the rates of ${rates.date}.'],
    notes: check.notes,
    sources: check.sources,
  );
}

String _notice(Region? region, RuleAgency? agency) {
  const read = 'Guidance only, not legal advice. Items are read by their names, on this phone.';
  return region == null || agency == null
      ? "$read Check the destination's official customs website before you travel."
      : '$read Limits come from official pages checked on ${region.verifiedAt}. Rules change, so confirm with ${agency.name} before you travel.';
}
