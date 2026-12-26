/// The customs check of a trip and the customs tags of its items, all
/// worked out on the phone.
library;

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';
import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/airports.dart';
import 'duty_free.dart';
import 'full_check.dart';
import 'item_reader.dart';
import 'rates.dart';
import 'rules.dart';

enum CustomsSeverity {
  high,
  medium,
  low;

  /// Low for anything else.
  static CustomsSeverity fromJson(Object? value) => switch (value) {
    'high' => high,
    'medium' => medium,
    _ => low,
  };
}

class CustomsRecommendation {
  const CustomsRecommendation({
    required this.severity,
    required this.title,
    required this.action,
    required this.rationale,
    required this.relatedItems,
    this.sources,
    this.topic,
  });

  factory CustomsRecommendation.fromJson(JsonMap json) => CustomsRecommendation(
    severity: CustomsSeverity.fromJson(json['severity']),
    title: asString(json['title']) ?? '',
    action: asString(json['action']) ?? '',
    rationale: asString(json['rationale']) ?? '',
    relatedItems: [for (final item in asList(json['relatedItems'])) ?asString(item)],
    sources: json['sources'] is List ? [for (final id in asList(json['sources'])) ?asString(id)] : null,
    topic: asText(json['topic']),
  );

  final CustomsSeverity severity;
  final String title;
  final String action;
  final String rationale;
  final List<String> relatedItems;

  /// Ids of the official pages behind it, from [CustomsAnalysisResult.sources].
  final List<String>? sources;

  /// The kind of goods it is about, such as `medicine` or `alcohol`. Null
  /// for results stored before topics, which keep their ticks by title.
  final String? topic;

  JsonMap toJson() => compactJson({
    'severity': severity.name,
    'title': title,
    'action': action,
    'rationale': rationale,
    'relatedItems': relatedItems,
    'sources': sources,
    'topic': topic,
  });
}

/// How a customs tag is coloured: `neutral` is the TypeScript app's `default`.
enum CustomsTagColor { error, warning, info, neutral }

class ProductCustomsTag {
  const ProductCustomsTag({required this.id, required this.label, required this.color});

  final String id;
  final String label;
  final CustomsTagColor color;

  @override
  bool operator ==(Object other) => other is ProductCustomsTag && other.id == id && other.label == label && other.color == color;

  @override
  int get hashCode => Object.hash(id, label, color);

  @override
  String toString() => 'ProductCustomsTag($id, $label, ${color.name})';
}

/// An official page the check relied on.
class OfficialSource {
  const OfficialSource({required this.id, required this.title, required this.url, this.language});

  factory OfficialSource.fromJson(JsonMap json) => OfficialSource(
    id: asString(json['id']) ?? '',
    title: asString(json['title']) ?? '',
    url: asString(json['url']) ?? '',
    language: asString(json['language']),
  );

  final String id;
  final String title;
  final String url;
  final String? language;

  JsonMap toJson() => compactJson({'id': id, 'title': title, 'url': url, 'language': language});
}

class CustomsAnalysisResult {
  const CustomsAnalysisResult({
    required this.destinationLabel,
    required this.borderAgencyName,
    required this.summary,
    required this.recommendations,
    required this.generatedAt,
    this.borderAgencyUrl,
    this.notice,
    this.allowance,
    this.sources,
  });

  factory CustomsAnalysisResult.fromJson(JsonMap json) => CustomsAnalysisResult(
    destinationLabel: asString(json['destinationLabel']) ?? '',
    borderAgencyName: asString(json['borderAgencyName']) ?? '',
    borderAgencyUrl: asString(json['borderAgencyUrl']),
    summary: asString(json['summary']) ?? '',
    recommendations: [
      for (final entry in asList(json['recommendations']))
        if (asMap(entry) case final r?) CustomsRecommendation.fromJson(r),
    ],
    generatedAt: asString(json['generatedAt']) ?? '',
    notice: asString(json['notice']),
    allowance: asMap(json['allowance']) == null ? null : AllowanceCheck.fromJson(asMap(json['allowance'])!),
    sources: json['sources'] is List
        ? [
            for (final entry in asList(json['sources']))
              if (asMap(entry) case final s?) OfficialSource.fromJson(s),
          ]
        : null,
  );

  final String destinationLabel;
  final String borderAgencyName;

  /// The border agency's official site; null where the rules don't name one.
  final String? borderAgencyUrl;
  final String summary;
  final List<CustomsRecommendation> recommendations;
  final String generatedAt;
  final String? notice;

  /// The duty-free allowance check; null when the destination's country isn't known.
  final AllowanceCheck? allowance;

  /// The official pages the check relied on.
  final List<OfficialSource>? sources;

  JsonMap toJson() => compactJson({
    'destinationLabel': destinationLabel,
    'borderAgencyName': borderAgencyName,
    'borderAgencyUrl': borderAgencyUrl,
    'summary': summary,
    'recommendations': [for (final r in recommendations) r.toJson()],
    'generatedAt': generatedAt,
    'notice': notice,
    'allowance': allowance?.toJson(),
    'sources': sources == null ? null : [for (final s in sources!) s.toJson()],
  });
}

const _declare = ProductCustomsTag(id: 'declare', label: 'Declare', color: CustomsTagColor.error);
const _medicineTag = ProductCustomsTag(id: 'medicine', label: 'Medication Check', color: CustomsTagColor.warning);
const _biosecurityTag = ProductCustomsTag(id: 'biosecurity', label: 'Biosecurity', color: CustomsTagColor.warning);
const _dutyTag = ProductCustomsTag(id: 'duty', label: 'Duty Limit', color: CustomsTagColor.warning);
const _batteryTag = ProductCustomsTag(id: 'battery', label: 'Battery Control', color: CustomsTagColor.info);
const _valuationTag = ProductCustomsTag(id: 'valuation', label: 'Valuation Proof', color: CustomsTagColor.neutral);
const _strictQuarantineTag = ProductCustomsTag(id: 'strict-quarantine', label: 'Strict Quarantine', color: CustomsTagColor.error);

/// The tags of each customs category. Only medicines, food and alcohol and
/// tobacco are customs declarations;
/// batteries and valuables have tags of their own, for the airline and for
/// proof of ownership, but nothing to declare.
const _categoryTags = {
  'medicine': [_declare, _medicineTag],
  'biosecurity': [_declare, _biosecurityTag],
  'alcohol_tobacco': [_declare, _dutyTag],
  'battery_electronics': [_batteryTag],
  'high_value': [_valuationTag],
};

List<ProductCustomsTag> _tagsFromCategories(List<String> categories, String? destinationCountryCode) {
  final tagsById = <String, ProductCustomsTag>{};
  for (final category in categories) {
    for (final tag in _categoryTags[category] ?? const <ProductCustomsTag>[]) {
      tagsById[tag.id] = tag;
    }
  }
  // For AU/NZ add strict quarantine to biosecurity products
  final destination = destinationCountryCode?.toUpperCase();
  if ((destination == 'AU' || destination == 'NZ') && categories.contains('biosecurity')) {
    tagsById[_strictQuarantineTag.id] = _strictQuarantineTag;
  }
  return [...tagsById.values];
}

/// A number as JavaScript writes it in text: `12.5`, `700`, not `700.0`.
String _jsText(num? n) => n == null ? '' : jsNumber(n).toString();

/// Changes whenever anything the check depends on changes, so a stored
/// result is never shown once an item was edited. The app's [release] is in
/// it because the rule files change with the app, and so is the time
/// abroad, [hoursAway], when it is known.
String computeTripContentHash(Trip trip, List<Luggage> luggages, {String release = '', int? hoursAway}) {
  final tripPart = [
    'device:$release',
    trip.name,
    trip.fromAirportCode ?? '',
    trip.toAirportCode ?? '',
    trip.direction?.name ?? '',
    if (hoursAway != null) 'away:$hoursAway',
  ].join('|');
  final luggagesPart = luggages
      .sorted((a, b) => a.id.compareTo(b.id))
      .map(
        (l) => l.products
            .sorted((a, b) => a.id.compareTo(b.id))
            .map(
              (p) => [
                p.id,
                p.name,
                p.quantity,
                _jsText(p.value),
                p.currency ?? '',
                p.boughtOnTrip == true ? 1 : 0,
                _jsText(p.volumeMl),
                if ([p.brand, p.description, p.netContent].any((text) => text?.isNotEmpty ?? false))
                  jsonEncode([p.brand ?? '', p.description ?? '', p.netContent ?? '']),
              ].join(':'),
            )
            .join(','),
      )
      .join(';');
  return '$tripPart::$luggagesPart';
}

/// How many whole hours the traveller was abroad, for a return [trip]
/// linked to its [outbound] trip: from leaving on the outbound flight to
/// landing back, or to the return flight's departure when its landing time
/// isn't known. Null for any other trip, or when a time is missing. It
/// rounds down and falls back to the departure, both of which give fewer
/// hours, so a traveller near a threshold gets the stricter allowance.
int? hoursAway(Trip trip, Trip? outbound) {
  if (trip.direction != TripDirection.incoming || outbound == null || trip.outboundTripId != outbound.id) return null;
  final left = parseIso(outbound.estimatedDepartureAt ?? outbound.departureAt);
  final back = parseIso(trip.arrivalAt ?? trip.estimatedDepartureAt ?? trip.departureAt);
  if (left == null || back == null) return null;
  final hours = back.difference(left).inHours;
  return hours > 0 ? hours : null;
}

/// The customs tags of an item read as [facts], for an arrival in [destinationCountryCode].
List<ProductCustomsTag> customsTagsOf(ItemFacts facts, [String? destinationCountryCode]) =>
    _tagsFromCategories(facts.categories, destinationCountryCode);

String? _trimmedCode(String? code) {
  final trimmed = code?.trim().toUpperCase();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Runs the customs check of a trip and keeps its result.
class CustomsAdvisor {
  CustomsAdvisor(
    this._store, {
    required this.airports,
    required this.rules,
    required this.rates,
    this.reader = const ItemReader(),
    this.now = DateTime.now,
  });

  final RecordStore _store;

  /// Finds an airport by its code.
  final Future<AirportInfo?> Function(String code) airports;

  /// Load the rule files and the exchange rates shipped with the app.
  final Future<RuleSet> Function() rules;
  final Future<Rates> Function() rates;
  final ItemReader reader;

  /// The clock, which tests fix.
  final DateTime Function() now;

  /// The result stored for the trip, while its content still has [hash].
  CustomsAnalysisResult? getCachedCustomsAnalysis(String tripId, String hash) {
    final entry = asMap(asMap(_store.readJson(StorageKeys.customsCache))?[tripId]);
    if (entry == null || entry['hash'] != hash) return null;
    final result = asMap(entry['result']);
    return result == null ? null : CustomsAnalysisResult.fromJson(result);
  }

  void setCachedCustomsAnalysis(String tripId, String hash, CustomsAnalysisResult result) {
    // A corrupt cache is started again.
    final all = {...?asMap(_store.readJson(StorageKeys.customsCache))};
    all[tripId] = {'hash': hash, 'result': result.toJson()};
    _store.writeJson(StorageKeys.customsCache, all);
  }

  /// The check of [trip] for everything in [luggages], with the time abroad
  /// ([hoursAway]) for the allowances that depend on it.
  Future<CustomsAnalysisResult> analyzeTripCustoms(Trip trip, List<Luggage> luggages, {int? hoursAway}) async {
    final toCode = _trimmedCode(trip.toAirportCode);
    final fromCode = _trimmedCode(trip.fromAirportCode);
    final (to, from, ruleSet, fx) = await (
      toCode == null ? Future<AirportInfo?>.value() : airports(toCode),
      fromCode == null ? Future<AirportInfo?>.value() : airports(fromCode),
      rules(),
      rates(),
    ).wait;
    final country = to?.countryCode ?? '';
    final region = ruleSet.forCountry(country);
    final city = to == null || to.city.isEmpty ? toCode : to.city;
    final agency = region?.agency(country);

    final check = checkCustoms(
      region: region,
      trip: AllowanceTrip(
        origin: from?.countryCode ?? '',
        destination: country,
        // An incoming trip brings the traveller home; an outgoing one takes them abroad.
        traveller: trip.direction == TripDirection.incoming ? 'resident' : 'visitor',
        hoursAway: hoursAway,
      ),
      place: city ?? 'your destination',
      products: [for (final luggage in luggages) ...luggage.products],
      reader: reader,
      rates: fx,
    );
    // Without the country no limit can be looked up: say which of the two is missing.
    final missing = toCode == null
        ? ' Add an arrival airport to check its limits.'
        : country.isEmpty
        ? " Couldn't tell which country $toCode is in, so its limits aren't checked."
        : '';
    return CustomsAnalysisResult(
      destinationLabel: toCode == null ? 'Unknown destination' : '$city (${[toCode, if (country.isNotEmpty) country].join(', ')})',
      borderAgencyName: agency?.name ?? 'Destination border and customs authority',
      borderAgencyUrl: agency?.url,
      summary: '${check.summary}$missing',
      recommendations: check.recommendations,
      generatedAt: isoString(now()),
      notice: check.notice,
      allowance: country.isEmpty ? null : check.allowance,
      sources: check.sources,
    );
  }
}

final customsAdvisorProvider = Provider<CustomsAdvisor>(
  (ref) => CustomsAdvisor(
    ref.watch(recordStoreProvider),
    airports: (code) => ref.read(airportInfoProvider(code).future),
    rules: () => ref.read(customsRulesProvider.future),
    rates: () => ref.read(ratesProvider.future),
    reader: ref.watch(itemReaderProvider),
    now: ref.watch(clockProvider),
  ),
);
