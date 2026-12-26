/// Each region's customs rules: border agencies, official sources, duty-free
/// allowances and the restrictions the check may show. They live in
/// `assets/customs/*.json`, one file per region. Every number and text in
/// them was copied from an official page, with a quote.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/assets.dart';
import '../../core/json.dart';
import 'traits.dart';

/// What the allowances count an item as. `none` is everything that is
/// neither alcohol nor tobacco.
const alcoholKinds = ['beer', 'cider', 'wine', 'sparkling_wine', 'fortified_wine', 'spirits', 'other_alcohol'];
const tobaccoKinds = ['cigarettes', 'cigarillos', 'cigars', 'smoking_tobacco', 'heated_tobacco', 'e_liquid'];

/// How much a restriction matters, as the check's advice says it.
const ruleSeverities = ['high', 'medium', 'low'];

/// The rule files' names. An asset can't be listed at run time without
/// reading the whole manifest, so a test checks this against the folder.
const ruleFileIds = ['ae', 'au', 'ca', 'ch', 'dz', 'eg', 'eu', 'jp', 'ma', 'nz', 'sg', 'tn', 'tr', 'uk', 'us'];

final _country = RegExp(r'^[A-Z]{2}$');
final _currency = RegExp(r'^[A-Z]{3}$');

Never _bad(String message) => throw FormatException(message);

JsonMap _object(Object? value, String what, Set<String> allowed) {
  final map = asMap(value) ?? _bad('$what is not an object');
  final unknown = map.keys.where((key) => !allowed.contains(key));
  if (unknown.isNotEmpty) _bad('$what has an unknown field "${unknown.first}"');
  return map;
}

String _text(JsonMap map, String key, String what) {
  final text = asString(map[key])?.trim() ?? '';
  return text.isEmpty ? _bad('$what needs "$key"') : text;
}

List<String> _strings(Object? value) => [for (final entry in asList(value)) ?asString(entry)];

List<String> _countries(Object? value, String what) {
  final codes = _strings(value);
  for (final code in codes) {
    if (!_country.hasMatch(code)) _bad('$what: "$code" is not an upper-case ISO country code');
  }
  return codes;
}

String _https(JsonMap map, String what) {
  final url = _text(map, 'url', what);
  return url.startsWith('https://') ? url : _bad('$what needs an https address');
}

class RuleSource {
  RuleSource._(JsonMap json)
    : id = _text(json, 'id', 'a source'),
      title = _text(json, 'title', 'a source'),
      url = _https(json, 'a source'),
      language = asString(json['language']);

  final String id;
  final String title;
  final String url;
  final String? language;
}

class RuleAgency {
  RuleAgency._(JsonMap json) : name = _text(json, 'name', 'an agency'), url = _https(json, 'an agency');

  final String name;
  final String url;
}

/// The trips a [Variant] is for.
class RuleCondition {
  RuleCondition._(JsonMap json)
    : traveller = asString(json['traveller']) ?? '',
      minHoursAway = asDouble(json['minHoursAway']) ?? 0,
      notFrom = _countries(json['notFrom'], 'notFrom') {
    if (!const {'', 'any', 'resident', 'visitor'}.contains(traveller)) _bad('traveller "$traveller" is not resident, visitor or any');
  }

  /// `resident`, `visitor`, or `any` or empty for both.
  final String traveller;
  final double minHoursAway;

  /// Arrivals from these countries don't get the variant: Singapore gives
  /// no liquor allowance to arrivals from Malaysia.
  final List<String> notFrom;
}

class GoodsLimit {
  GoodsLimit._(JsonMap json)
    : amount = asDouble(json['amount']) ?? -1,
      currency = asString(json['currency']) ?? '',
      includesAlcoholTobacco = asBool(json['includesAlcoholTobacco']) ?? false,
      source = asString(json['source']) ?? '' {
    if (amount < 0 || !_currency.hasMatch(currency)) _bad('goods needs an amount and an ISO currency');
  }

  final double amount;
  final String currency;

  /// Alcohol and tobacco count in the value too (Switzerland), where most
  /// regions give them allowances of their own.
  final bool includesAlcoholTobacco;
  final String source;
}

class RuleAlternative {
  RuleAlternative._(JsonMap json, List<String> kinds)
    : label = asString(json['label']) ?? '',
      types = _strings(json['types']),
      abvMin = asDouble(json['abvMin']),
      abvMinExclusive = asBool(json['abvMinExclusive']) ?? false,
      abvMax = asDouble(json['abvMax']),
      litres = asDouble(json['litres']),
      count = asDouble(json['count']),
      grams = asDouble(json['grams']),
      millilitres = asDouble(json['millilitres']) {
    final limits = [litres, count, grams, millilitres].nonNulls;
    if (limits.length != 1) _bad('alternative "$label" needs exactly one of litres, count, grams or millilitres');
    if (limits.single < 0) _bad('alternative "$label" has a negative limit');
    for (final type in types) {
      if (!kinds.contains(type)) _bad('alternative "$label" has unknown type "$type"');
    }
    if (types.isEmpty && abvMin == null && abvMax == null) _bad('alternative "$label" matches nothing: give types or a strength range');
    if ((abvMin ?? 0) > (abvMax ?? double.infinity)) _bad('alternative "$label" has abvMin above abvMax');
  }

  final String label;
  final List<String> types;
  final double? abvMin;
  final bool abvMinExclusive;
  final double? abvMax;
  final double? litres;
  final double? count;
  final double? grams;
  final double? millilitres;
}

/// One allowance. Its alternatives share it: a traveller may use part of
/// each, as long as the shares add up to one whole allowance at most. When
/// [exclusive], the traveller picks one alternative instead (Canada: wine or
/// any alcohol or beer), so one of them must cover everything in the group.
class RuleGroup {
  RuleGroup._(JsonMap json, List<String> kinds)
    : label = _text(json, 'label', 'a group'),
      exclusive = asBool(json['exclusive']) ?? false,
      alternatives = [
        for (final entry in asList(json['alternatives']))
          RuleAlternative._(
            _object(entry, 'an alternative', const {
              'label', 'types', 'abvMin', 'abvMinExclusive', 'abvMax', 'litres', 'count', 'grams', 'millilitres', //
            }),
            kinds,
          ),
      ],
      source = asString(json['source']) ?? '' {
    if (alternatives.isEmpty) _bad('group "$label" needs alternatives');
  }

  final String label;
  final bool exclusive;
  final List<RuleAlternative> alternatives;
  final String source;
}

/// A cap on everything in the section together, on top of the groups
/// (Singapore: 2 L of liquor in all, of which at most 1 L is spirits).
class RuleTotal {
  RuleTotal._(JsonMap json)
    : label = _text(json, 'label', 'a total'),
      litres = asDouble(json['litres']) ?? -1,
      source = asString(json['source']) ?? '' {
    if (litres < 0) _bad('total "$label" needs litres');
  }

  final String label;
  final double litres;
  final String source;
}

class ExciseLimits {
  ExciseLimits._(JsonMap json, List<String> kinds)
    : minAge = asInt(json['minAge']) ?? 0,
      groups = [
        for (final entry in asList(json['groups']))
          RuleGroup._(_object(entry, 'a group', const {'label', 'exclusive', 'alternatives', 'source', 'quote'}), kinds),
      ],
      total = json['total'] == null ? null : RuleTotal._(_object(json['total'], 'a total', const {'label', 'litres', 'source', 'quote'})) {
    if (total != null && kinds != alcoholKinds) _bad('only alcohol has a total');
  }

  final int minAge;
  final List<RuleGroup> groups;
  final RuleTotal? total;
}

/// One set of allowances. The first of a region's variants that fits the trip is used.
class RuleVariant {
  RuleVariant._(JsonMap json)
    : when = RuleCondition._(_object(json['when'] ?? const <String, Object?>{}, 'when', const {'traveller', 'minHoursAway', 'notFrom'})),
      goods = json['goods'] == null
          ? null
          : GoodsLimit._(_object(json['goods'], 'goods', const {'amount', 'currency', 'includesAlcoholTobacco', 'source', 'quote'})),
      alcohol = _limits(json['alcohol'], 'alcohol', alcoholKinds),
      tobacco = _limits(json['tobacco'], 'tobacco', tobaccoKinds);

  static ExciseLimits? _limits(Object? json, String what, List<String> kinds) =>
      json == null ? null : ExciseLimits._(_object(json, what, const {'minAge', 'groups', 'total'}), kinds);

  final RuleCondition when;
  final GoodsLimit? goods;
  final ExciseLimits? alcohol;
  final ExciseLimits? tobacco;
}

/// The part of the allowance whose excess shows a restriction.
const overSections = ['goods', 'alcohol', 'tobacco'];

/// When a [Restriction] is shown: for items with any of [traits], or once
/// an allowance in [over] is used up.
class RestrictionTrigger {
  RestrictionTrigger._(JsonMap json)
    : traits = [for (final name in _strings(json['traits'])) ItemTrait.fromJson(name) ?? _bad('unknown trait "$name"')],
      over = _strings(json['over']),
      from = _countries(json['from'], 'from'),
      notFrom = _countries(json['notFrom'], 'notFrom'),
      traveller = asString(json['traveller']) ?? '',
      insideToo = asBool(json['insideToo']) ?? false {
    if (!const {'', 'resident', 'visitor'}.contains(traveller)) _bad('traveller "$traveller" is not resident or visitor');
    if (traits.isEmpty && over.isEmpty) _bad('a trigger needs traits or over');
    for (final section in over) {
      if (!overSections.contains(section)) _bad('unknown section "$section" in over');
    }
  }

  final List<ItemTrait> traits;
  final List<String> over;

  /// Only for arrivals from these countries, when given.
  final List<String> from;

  /// Never for arrivals from these.
  final List<String> notFrom;

  /// Only for someone returning home (`resident`) or visiting (`visitor`);
  /// empty for both.
  final String traveller;

  /// Also for a trip with no customs limits, inside the EU for example.
  final bool insideToo;

  /// Whether the rule is about this [traveller] arriving from [origin].
  /// Either one, when unknown, matches: advice too many is better than
  /// advice missed.
  bool fits({required String origin, required String traveller}) {
    if (this.traveller.isNotEmpty && traveller.isNotEmpty && this.traveller != traveller) return false;
    return origin.isEmpty || ((from.isEmpty || from.contains(origin)) && !notFrom.contains(origin));
  }
}

/// A rule on what may be brought in, in the official page's own terms.
class Restriction {
  Restriction._(JsonMap json)
    : topic = _text(json, 'topic', 'a restriction'),
      text = _text(json, 'text', 'a restriction'),
      source = asString(json['source']) ?? '',
      title = asString(json['title']),
      severity = asString(json['severity']),
      when = json['when'] == null
          ? null
          : RestrictionTrigger._(_object(json['when'], 'when', const {'traits', 'over', 'from', 'notFrom', 'traveller', 'insideToo'})) {
    if (when != null && (title == null || !ruleSeverities.contains(severity))) {
      _bad('a restriction with "when" needs a title and a severity');
    }
  }

  final String topic;
  final String text;
  final String source;

  /// The advice's heading, and how much it matters. Null, like [when], for
  /// a rule no packed item can point to, such as one about pets.
  final String? title;
  final String? severity;
  final RestrictionTrigger? when;
}

class Region {
  Region._(JsonMap json)
    : id = _text(json, 'id', 'a region'),
      name = _text(json, 'name', 'a region'),
      countries = _countries(json['countries'], 'countries'),
      freeMovementFrom = _countries(json['freeMovementFrom'], 'freeMovementFrom'),
      agencies = {
        for (final MapEntry(:key, :value) in (asMap(json['agencies']) ?? const <String, Object?>{}).entries)
          key: RuleAgency._(_object(value, 'agency $key', const {'name', 'url'})),
      },
      sources = [
        for (final entry in asList(json['sources'])) RuleSource._(_object(entry, 'a source', const {'id', 'title', 'url', 'language'})),
      ],
      variants = [
        for (final entry in asList(json['variants']))
          RuleVariant._(_object(entry, 'a variant', const {'when', 'goods', 'alcohol', 'tobacco'})),
      ],
      restrictions = [
        for (final entry in asList(json['restrictions']))
          Restriction._(_object(entry, 'a restriction', const {'topic', 'text', 'source', 'title', 'severity', 'when'})),
      ],
      notes = _strings(json['notes']),
      verifiedAt = asString(json['verifiedAt']) ?? '' {
    if (countries.isEmpty) _bad('$id has no countries');
    if (DateTime.tryParse(verifiedAt) == null) _bad('$id needs the date it was verified');
    if (!agencies.containsKey('*')) {
      for (final country in countries) {
        if (!agencies.containsKey(country)) _bad('$id has no agency for $country and no default "*" agency');
      }
    }
    final ids = <String>{};
    for (final source in sources) {
      if (!ids.add(source.id)) _bad('$id uses source id "${source.id}" twice');
    }
    final cited = [
      for (final v in variants) ...[
        ?v.goods?.source,
        for (final limits in [v.alcohol, v.tobacco].nonNulls) ...[for (final g in limits.groups) g.source, ?limits.total?.source],
      ],
      for (final r in restrictions) r.source,
    ];
    for (final source in cited) {
      if (!ids.contains(source)) _bad('$id cites unknown source "$source"');
    }
  }

  factory Region.parse(String text) => Region._(
    _object(jsonDecode(text), 'the file', const {
      'id', 'name', 'countries', 'freeMovementFrom', 'currency', 'agencies', 'sources', 'variants', 'restrictions', 'notes', 'gaps', //
      'verifiedAt',
    }),
  );

  final String id;
  final String name;
  final List<String> countries;

  /// Arrivals from these countries have no allowance limits.
  final List<String> freeMovementFrom;
  final Map<String, RuleAgency> agencies;
  final List<RuleSource> sources;
  final List<RuleVariant> variants;
  final List<Restriction> restrictions;
  final List<String> notes;

  /// When the file was last checked against its sources, YYYY-MM-DD.
  final String verifiedAt;

  /// The border agency for an arrival in [country].
  RuleAgency agency(String country) => agencies[country.toUpperCase()] ?? agencies['*']!;
}

/// Every region, by the country a traveller lands in.
class RuleSet {
  RuleSet(this.regions) {
    final ids = <String>{};
    for (final region in regions) {
      if (!ids.add(region.id)) _bad('region id "${region.id}" is used twice');
      for (final country in region.countries) {
        if (_byCountry.containsKey(country)) _bad('country $country is in two regions');
        _byCountry[country] = region;
      }
    }
  }

  final List<Region> regions;
  final _byCountry = <String, Region>{};

  /// The rules for an arrival in [country], or null when there are none.
  Region? forCountry(String country) => _byCountry[country.toUpperCase()];
}

/// The rule files shipped with the app.
final customsRulesProvider = FutureProvider<RuleSet>(
  (ref) async => RuleSet(await Future.wait([for (final id in ruleFileIds) readAsset('assets/customs/$id.json').then(Region.parse)])),
);
