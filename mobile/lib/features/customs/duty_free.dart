/// The duty-free allowance check: a trip's items against its destination's
/// limits for alcohol, tobacco and goods bought abroad.
library;

import 'dart:math' as math;

import '../../core/json.dart';
import 'rules.dart';

List<String> _strings(Object? value) => [for (final entry in asList(value)) ?asString(entry)];

/// The journey, as far as the allowances depend on it.
class AllowanceTrip {
  const AllowanceTrip({required this.destination, this.origin = '', this.traveller = '', this.hoursAway});

  /// Country codes; [origin] is empty when unknown.
  final String origin;
  final String destination;

  /// `resident` (returning home) or `visitor`; empty when unknown.
  final String traveller;

  /// Whole hours abroad; null when unknown.
  final int? hoursAway;
}

/// One packed item, with what was read from its text.
class AllowanceItem {
  const AllowanceItem({
    required this.ref,
    this.quantity = 1,
    this.kind = 'none',
    this.abv = 0,
    this.litresPerUnit = 0,
    this.countPerUnit = 0,
    this.gramsPerUnit = 0,
    this.millilitresPerUnit = 0,
    this.value = 0,
    this.currency = '',
    this.boughtOnTrip = false,
  });

  final String ref;
  final int quantity;

  /// `none`, or one of [alcoholKinds] or [tobaccoKinds].
  final String kind;
  final double abv;
  final double litresPerUnit;
  final double countPerUnit;
  final double gramsPerUnit;
  final double millilitresPerUnit;

  /// The price of one unit; 0 when unknown.
  final double value;
  final String currency;
  final bool boughtOnTrip;

  int get _units => math.max(quantity, 1);
  bool get _excise => kind != 'none' && kind.isNotEmpty;
}

/// Changes an amount between two ISO currencies, or null without a rate.
typedef Convert = double? Function(double amount, String from, String to);

double _round(double value, int decimals) {
  final factor = math.pow(10, decimals);
  return (value * factor).round() / factor;
}

/// `22`, not `22.0`.
String _number(double value) => '${jsNumber(value)}';

String _hours(double hours) {
  if (hours >= 24 && hours % 24 == 0) {
    final days = hours / 24;
    return days == 1 ? '1 day' : '${_number(days)} days';
  }
  return '${_number(hours)} hours';
}

/// Compares [items] with the allowances of [region], which is null when
/// there are no rules for the destination. Items are named by their refs.
AllowanceCheck checkAllowance(Region? region, AllowanceTrip trip, List<AllowanceItem> items, {Convert? convert}) {
  final origin = trip.origin.toUpperCase();
  if (origin.isNotEmpty && origin == trip.destination.toUpperCase()) return const AllowanceCheck(status: 'domestic');
  if (region == null) return const AllowanceCheck(status: 'unsupported');
  AllowanceCheck bare(String status) => AllowanceCheck(status: status, region: region.id, regionName: region.name, notes: region.notes);
  if (region.freeMovementFrom.contains(origin)) return bare('exempt');

  final picked = _variantFor(region, trip, origin);
  if (picked == null) return bare('unsupported');
  final (variant, assumed) = picked;
  final assumptions = [
    'You are an adult travelling by air.',
    ...assumed,
    if (origin.isEmpty && region.freeMovementFrom.isNotEmpty) 'You are arriving from outside ${region.name}.',
  ];

  final sources = <String>{};
  final limit = variant.goods;
  final goods = limit == null ? null : _checkGoods(limit, items, convert);
  if (limit != null) sources.add(limit.source);

  final groups = <AllowanceGroup>[];
  final claimed = <String>{};
  for (final (section, limits, kinds) in [('alcohol', variant.alcohol, alcoholKinds), ('tobacco', variant.tobacco, tobaccoKinds)]) {
    if (limits == null) continue;
    if (limits.minAge > 0) assumptions.add('The $section allowance is for travellers aged ${limits.minAge} or over.');
    for (final group in limits.groups) {
      if (_checkGroup(section, group, items, claimed) case final checked?) {
        groups.add(checked);
        sources.add(group.source);
      }
    }
    if (limits.total case final total?) {
      if (_checkTotal(section, total, items, kinds) case final checked?) {
        groups.add(checked);
        sources.add(total.source);
      }
    }
  }

  final over = goods?.status == 'over' || groups.any((g) => g.status == 'over');
  return AllowanceCheck(
    status: over ? 'over' : 'within',
    region: region.id,
    regionName: region.name,
    goods: goods,
    groups: groups,
    // Alcohol or tobacco that no allowance covers.
    uncovered: [
      for (final item in items)
        if (item._excise && !claimed.contains(item.ref)) item.ref,
    ],
    assumptions: assumptions,
    notes: region.notes,
    sources: sources.toList(),
  );
}

/// The first variant that fits the trip, and what was assumed where the
/// trip leaves out something the variant depends on.
(RuleVariant, List<String>)? _variantFor(Region region, AllowanceTrip trip, String origin) {
  final forAnyone = region.variants.any((v) => v.when.traveller.isEmpty || v.when.traveller == 'any');
  for (final variant in region.variants) {
    final when = variant.when;
    final assumed = <String>[];
    if (when.traveller == 'resident' || when.traveller == 'visitor') {
      if (trip.traveller.isEmpty) {
        if (forAnyone) continue;
        assumed.add('You are a ${when.traveller}.');
      } else if (trip.traveller != when.traveller) {
        continue;
      }
    }
    if (when.notFrom.isNotEmpty) {
      if (origin.isEmpty) {
        assumed.add('You are not arriving from ${when.notFrom.join(' or ')}.');
      } else if (when.notFrom.contains(origin)) {
        continue;
      }
    }
    if (when.minHoursAway > 0) {
      final away = trip.hoursAway;
      if (away == null || away <= 0) {
        assumed.add('You were away at least ${_hours(when.minHoursAway)}.');
      } else if (away < when.minHoursAway) {
        continue;
      }
    }
    return (variant, assumed);
  }
  return null;
}

GoodsCheck _checkGoods(GoodsLimit limit, List<AllowanceItem> items, Convert? convert) {
  final counted = <String>[], unpriced = <String>[], unconverted = <String>[];
  var total = 0.0;
  for (final item in items) {
    // Alcohol and tobacco usually have allowances of their own.
    if (!item.boughtOnTrip || (item._excise && !limit.includesAlcoholTobacco)) continue;
    if (item.value <= 0) {
      unpriced.add(item.ref);
      continue;
    }
    final amount = item.value * item._units;
    final from = item.currency.toUpperCase();
    final converted = from == limit.currency ? amount : (from.isEmpty ? null : convert?.call(amount, from, limit.currency));
    if (converted == null || !converted.isFinite || converted <= 0) {
      unconverted.add(item.ref);
      continue;
    }
    total += converted;
    counted.add(item.ref);
  }
  total = _round(total, 2);
  return GoodsCheck(
    status: total > limit.amount
        ? 'over'
        : unpriced.isNotEmpty || unconverted.isNotEmpty
        ? 'incomplete'
        : counted.isEmpty
        ? 'nothing_counted'
        : 'within',
    limit: limit.amount,
    total: total,
    currency: limit.currency,
    counted: counted,
    unpriced: unpriced,
    unconverted: unconverted,
    source: limit.source,
  );
}

extension on RuleAlternative {
  (double limit, String unit) get limit => switch (this) {
    RuleAlternative(:final litres?) => (litres, 'L'),
    RuleAlternative(:final millilitres?) => (millilitres, 'ml'),
    RuleAlternative(:final grams?) => (grams, 'g'),
    _ => (count!, 'items'),
  };

  bool matches(AllowanceItem item) {
    // A strength range alone still only matches alcohol.
    if (!(types.isEmpty ? alcoholKinds : types).contains(item.kind)) return false;
    if (abvMin case final min?) {
      if (abvMinExclusive ? item.abv <= min : item.abv < min) return false;
    }
    return item.abv <= (abvMax ?? double.infinity);
  }

  /// How much of this alternative's unit [item] holds, or null when its
  /// size couldn't be read.
  double? amount(AllowanceItem item) {
    final each = switch (limit.$2) {
      'L' => item.litresPerUnit,
      'ml' => item.millilitresPerUnit,
      'g' => item.gramsPerUnit,
      _ => item.countPerUnit,
    };
    return each <= 0 ? null : each * item._units;
  }

  String get description {
    if (label.isNotEmpty) return label;
    final name = types.isEmpty ? 'alcohol' : types.map((type) => type.replaceAll('_', ' ')).join(' or ');
    return switch ((abvMin, abvMax)) {
      (final min?, final max?) => '$name ${_number(min)}–${_number(max)}%',
      (final min?, null) => '$name over ${_number(min)}%',
      (null, final max?) => '$name up to ${_number(max)}%',
      _ => name,
    };
  }
}

/// Adds up the items one allowance covers, or null when it covers none. An
/// item counts in the first group that matches it, so [claimed] holds the
/// items already counted.
AllowanceGroup? _checkGroup(String section, RuleGroup group, List<AllowanceItem> items, Set<String> claimed) {
  final amounts = List.filled(group.alternatives.length, 0.0);
  final refs = [for (final _ in group.alternatives) <String>[]];
  final measured = <AllowanceItem>[];
  final unmeasured = <String>[];
  for (final item in items) {
    if (claimed.contains(item.ref)) continue;
    final i = group.alternatives.indexWhere((a) => a.matches(item));
    if (i < 0) continue;
    claimed.add(item.ref);
    if (group.alternatives[i].amount(item) case final amount?) {
      amounts[i] += amount;
      refs[i].add(item.ref);
      measured.add(item);
    } else {
      unmeasured.add(item.ref);
    }
  }
  if (measured.isEmpty && unmeasured.isEmpty) return null;

  AllowanceGroup result({required String status, required List<AllowanceLine> lines, double? used, bool? mixed}) => AllowanceGroup(
    section: section,
    label: group.label,
    status: status,
    lines: lines,
    used: used,
    unmeasured: unmeasured.isEmpty ? null : unmeasured,
    source: group.source,
    exclusive: group.exclusive ? true : null,
    mixed: mixed,
  );

  if (group.exclusive) {
    // The one alternative that covers every measured item with the least of
    // its limit. When none covers them all, the mix itself is over.
    (double used, AllowanceLine line)? best;
    for (final alternative in group.alternatives) {
      if (!measured.every(alternative.matches)) continue;
      final total = measured.fold(0.0, (sum, item) => sum + (alternative.amount(item) ?? 0));
      final (limit, unit) = alternative.limit;
      final used = limit > 0 ? total / limit : (total > 0 ? double.infinity : 0.0);
      if (best != null && used >= best.$1) continue;
      final line = AllowanceLine(
        label: alternative.description,
        amount: _round(total, 3),
        limit: limit,
        unit: unit,
        items: [for (final item in measured) item.ref],
      );
      best = (used, line);
    }
    if (best == null) {
      final lines = [
        for (final (i, alternative) in group.alternatives.indexed)
          if (refs[i].isNotEmpty) _line(alternative, amounts[i], refs[i]),
      ];
      return result(status: 'over', lines: lines, mixed: true);
    }
    if (best.$1.isInfinite) return result(status: 'over', lines: [best.$2]);
    final used = _round(best.$1, 3);
    return result(status: used > 1 ? 'over' : 'within', lines: [best.$2], used: used);
  }

  final lines = [
    for (final (i, alternative) in group.alternatives.indexed)
      if (refs[i].isNotEmpty) _line(alternative, amounts[i], refs[i]),
  ];
  // With no allowance at all, any amount is over.
  if (lines.any((line) => line.limit == 0 && line.amount > 0)) return result(status: 'over', lines: lines);
  final used = _round(lines.fold(0.0, (sum, line) => sum + (line.limit == 0 ? 0 : line.amount / line.limit)), 3);
  return result(status: used > 1 ? 'over' : 'within', lines: lines, used: used);
}

AllowanceLine _line(RuleAlternative alternative, double amount, List<String> refs) {
  final (limit, unit) = alternative.limit;
  return AllowanceLine(label: alternative.description, amount: _round(amount, 3), limit: limit, unit: unit, items: refs);
}

/// Adds up every measured item of the section against a cap that sits on
/// top of its groups, or null when there is none to add up.
AllowanceGroup? _checkTotal(String section, RuleTotal total, List<AllowanceItem> items, List<String> kinds) {
  final counted = [
    for (final item in items)
      if (kinds.contains(item.kind) && item.litresPerUnit > 0) item,
  ];
  if (counted.isEmpty) return null;
  final amount = _round(counted.fold(0.0, (sum, item) => sum + item.litresPerUnit * item._units), 3);
  final used = total.litres == 0 ? null : _round(amount / total.litres, 3);
  return AllowanceGroup(
    section: section,
    label: total.label,
    status: used == null || used > 1 ? 'over' : 'within',
    used: used,
    lines: [
      AllowanceLine(label: total.label, amount: amount, limit: total.litres, unit: 'L', items: [for (final item in counted) item.ref]),
    ],
    source: total.source,
  );
}

class AllowanceLine {
  const AllowanceLine({required this.label, required this.amount, required this.limit, required this.unit, required this.items});

  factory AllowanceLine.fromJson(JsonMap json) => AllowanceLine(
    label: asString(json['label']) ?? '',
    amount: asDouble(json['amount']) ?? 0,
    limit: asDouble(json['limit']) ?? 0,
    unit: asString(json['unit']) ?? '',
    items: _strings(json['items']),
  );

  final String label;
  final double amount;
  final double limit;

  /// `L`, `ml`, `g` or `items`.
  final String unit;
  final List<String> items;

  AllowanceLine withItems(List<String> items) => AllowanceLine(label: label, amount: amount, limit: limit, unit: unit, items: items);

  JsonMap toJson() => {'label': label, 'amount': jsNumber(amount), 'limit': jsNumber(limit), 'unit': unit, 'items': items};
}

class AllowanceGroup {
  const AllowanceGroup({
    required this.section,
    required this.label,
    required this.status,
    required this.lines,
    required this.source,
    this.used,
    this.unmeasured,
    this.exclusive,
    this.mixed,
  });

  factory AllowanceGroup.fromJson(JsonMap json) => AllowanceGroup(
    section: asString(json['section']) ?? '',
    label: asString(json['label']) ?? '',
    status: asString(json['status']) ?? '',
    used: asDouble(json['used']),
    lines: [
      for (final line in asList(json['lines']))
        if (asMap(line) case final line?) AllowanceLine.fromJson(line),
    ],
    unmeasured: json['unmeasured'] is List ? _strings(json['unmeasured']) : null,
    source: asString(json['source']) ?? '',
    exclusive: asBool(json['exclusive']),
    mixed: asBool(json['mixed']),
  );

  /// `alcohol` or `tobacco`.
  final String section;
  final String label;

  /// `within` or `over`.
  final String status;

  /// Share of the allowance used, 1 being all of it; absent for a zero limit.
  final double? used;
  final List<AllowanceLine> lines;
  final List<String>? unmeasured;
  final String source;
  final bool? exclusive;
  final bool? mixed;

  AllowanceGroup named(List<String> Function(List<String> refs) toNames) => AllowanceGroup(
    section: section,
    label: label,
    status: status,
    used: used,
    lines: [for (final line in lines) line.withItems(toNames(line.items))],
    unmeasured: unmeasured == null ? null : toNames(unmeasured!),
    source: source,
    exclusive: exclusive,
    mixed: mixed,
  );

  JsonMap toJson() => compactJson({
    'section': section,
    'label': label,
    'status': status,
    'used': jsNumber(used),
    'lines': [for (final line in lines) line.toJson()],
    'unmeasured': unmeasured,
    'source': source,
    'exclusive': exclusive,
    'mixed': mixed,
  });
}

class GoodsCheck {
  const GoodsCheck({
    required this.status,
    required this.limit,
    required this.total,
    required this.currency,
    required this.counted,
    required this.unpriced,
    required this.unconverted,
    required this.source,
  });

  factory GoodsCheck.fromJson(JsonMap json) => GoodsCheck(
    status: asString(json['status']) ?? '',
    limit: asDouble(json['limit']) ?? 0,
    total: asDouble(json['total']) ?? 0,
    currency: asString(json['currency']) ?? '',
    counted: _strings(json['counted']),
    unpriced: _strings(json['unpriced']),
    unconverted: _strings(json['unconverted']),
    source: asString(json['source']) ?? '',
  );

  /// `within`, `over`, `nothing_counted` or `incomplete`.
  final String status;
  final double limit;
  final double total;
  final String currency;
  final List<String> counted;
  final List<String> unpriced;
  final List<String> unconverted;
  final String source;

  GoodsCheck named(List<String> Function(List<String> refs) toNames) => GoodsCheck(
    status: status,
    limit: limit,
    total: total,
    currency: currency,
    counted: toNames(counted),
    unpriced: toNames(unpriced),
    unconverted: toNames(unconverted),
    source: source,
  );

  JsonMap toJson() => {
    'status': status,
    'limit': jsNumber(limit),
    'total': jsNumber(total),
    'currency': currency,
    'counted': counted,
    'unpriced': unpriced,
    'unconverted': unconverted,
    'source': source,
  };
}

/// What the allowance check found.
class AllowanceCheck {
  const AllowanceCheck({
    required this.status,
    this.region,
    this.regionName,
    this.goods,
    this.groups,
    this.uncovered,
    this.assumptions,
    this.notes,
    this.sources,
  });

  factory AllowanceCheck.fromJson(JsonMap json) {
    List<String>? strings(String key) => json[key] is List ? _strings(json[key]) : null;
    return AllowanceCheck(
      status: asString(json['status']) ?? '',
      region: asString(json['region']),
      regionName: asString(json['regionName']),
      goods: asMap(json['goods']) == null ? null : GoodsCheck.fromJson(asMap(json['goods'])!),
      groups: json['groups'] is List
          ? [
              for (final group in asList(json['groups']))
                if (asMap(group) case final group?) AllowanceGroup.fromJson(group),
            ]
          : null,
      uncovered: strings('uncovered'),
      assumptions: strings('assumptions'),
      notes: strings('notes'),
      sources: strings('sources'),
    );
  }

  /// `within`, `over`, `exempt`, `domestic` or `unsupported`.
  final String status;
  final String? region;
  final String? regionName;
  final GoodsCheck? goods;
  final List<AllowanceGroup>? groups;
  final List<String>? uncovered;
  final List<String>? assumptions;
  final List<String>? notes;
  final List<String>? sources;

  AllowanceCheck named(List<String> Function(List<String> refs) toNames) => AllowanceCheck(
    status: status,
    region: region,
    regionName: regionName,
    goods: goods?.named(toNames),
    groups: groups == null ? null : [for (final group in groups!) group.named(toNames)],
    uncovered: uncovered == null ? null : toNames(uncovered!),
    assumptions: assumptions,
    notes: notes,
    sources: sources,
  );

  JsonMap toJson() => compactJson({
    'status': status,
    'region': region,
    'regionName': regionName,
    'goods': goods?.toJson(),
    'groups': groups == null ? null : [for (final group in groups!) group.toJson()],
    'uncovered': uncovered,
    'assumptions': assumptions,
    'notes': notes,
    'sources': sources,
  });
}
