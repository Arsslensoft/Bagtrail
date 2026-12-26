/// What the trip page's customs check shares between its card and its
/// sheet: where the trip arrives, the customs tags of every item, the
/// result kept for the trip's content, and the check being run
/// (`TripDetailPage.tsx`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../utils/airports.dart';
import '../../utils/links.dart';
import 'advisor.dart';
import 'item_reader.dart';

/// Long enough for the analysis animation to read as work, short enough not to stall.
const customsMinAnalysis = Duration(milliseconds: 700);

/// Opens an official page or a border agency's site outside the app. Tests replace it.
final customsLinkOpenerProvider = Provider<Future<void> Function(Uri url)>((ref) => openExternalUrl);

/// Where the trip arrives, for the customs check: its arrival airport, or its
/// departure airport for a trip with only one.
@immutable
class CustomsDestination {
  const CustomsDestination({this.code, this.airport, this.loading = false});

  /// The airport code, upper case; null when the trip has neither airport.
  final String? code;

  /// The airport, once it has been looked up; null while it loads or when it is unknown.
  final AirportInfo? airport;

  /// The airport is still being looked up.
  final bool loading;

  /// The country's ISO code, which the customs rules are keyed by.
  String? get countryCode => airport?.countryCode;

  String? get _place => switch (airport) {
    final airport? => airport.city.isNotEmpty ? airport.city : airport.code,
    null => null,
  };

  /// The line under the card's title.
  String get arriving => switch ((_place, code)) {
    (final place?, _) => 'Arriving in $place',
    (null, final code?) => 'Arriving at $code',
    _ => 'Add a destination for local rules',
  };

  /// `Sydney (SYD)`, or the bare code until the airport is known; for the sheet.
  String? get label => switch ((_place, airport)) {
    (final place?, final airport?) => '$place (${airport.code})',
    _ => code,
  };

  @override
  bool operator ==(Object other) =>
      other is CustomsDestination && other.code == code && other.airport == airport && other.loading == loading;

  @override
  int get hashCode => Object.hash(code, airport, loading);
}

String? _code(String? code) {
  final upper = code?.trim().toUpperCase();
  return upper == null || upper.isEmpty ? null : upper;
}

/// The trip's destination, looked up once and kept while it is shown.
final customsDestinationProvider = Provider.family<CustomsDestination, String>((ref, tripId) {
  final trip = ref.watch(tripProvider(tripId));
  final code = _code(trip?.toAirportCode) ?? _code(trip?.fromAirportCode);
  if (code == null) return const CustomsDestination();
  final airport = ref.watch(airportInfoProvider(code));
  return CustomsDestination(code: code, airport: airport.value, loading: airport.isLoading);
});

/// The customs tags of every item packed for the trip, by product id, read
/// on the phone from what each item is. The trip page counts the items to
/// declare from it, and the bag page tags items.
final tripCustomsTagsProvider = Provider.family<Map<String, List<ProductCustomsTag>>, String>((ref, tripId) {
  final products = [for (final luggage in ref.watch(tripLuggagesProvider(tripId))) ...luggage.products];
  if (products.isEmpty) return const {};
  final country = ref.watch(customsDestinationProvider(tripId)).countryCode;
  final reader = ref.watch(itemReaderProvider);
  return {for (final product in products) product.id: customsTagsOf(reader.read(product), country)};
});

/// The customs tags of the items in one bag, by product id, read for the
/// destination of the bag's trip.
final luggageCustomsTagsProvider = Provider.family<Map<String, List<ProductCustomsTag>>, String>((ref, luggageId) {
  final luggage = ref.watch(luggageProvider(luggageId));
  if (luggage == null) return const {};
  final tags = ref.watch(tripCustomsTagsProvider(luggage.tripId));
  return {for (final product in luggage.products) product.id: tags[product.id] ?? const []};
});

/// How many of [luggage]'s products have to be declared.
int declareCountFor(Luggage luggage, Map<String, List<ProductCustomsTag>> tags) =>
    luggage.products.where((p) => tags[p.id]?.any((tag) => tag.id == 'declare') ?? false).length;

/// How many of the trip's products have to be declared, for the trip page's "Declare" tile.
final tripDeclareCountProvider = Provider.family<int, String>((ref, tripId) {
  final tags = ref.watch(tripCustomsTagsProvider(tripId));
  return ref.watch(tripLuggagesProvider(tripId)).fold(0, (sum, luggage) => sum + declareCountFor(luggage, tags));
});

const _severityRank = {CustomsTagColor.error: 0, CustomsTagColor.warning: 1, CustomsTagColor.info: 2, CustomsTagColor.neutral: 3};

/// Each tag on the trip's items with how many items carry it, the most
/// severe first, then the most common.
final customsTagSummaryProvider = Provider.family<List<({ProductCustomsTag tag, int count})>, String>((ref, tripId) {
  final counts = <String, ({ProductCustomsTag tag, int count})>{};
  for (final tags in ref.watch(tripCustomsTagsProvider(tripId)).values) {
    for (final tag in tags) {
      counts[tag.id] = (tag: tag, count: (counts[tag.id]?.count ?? 0) + 1);
    }
  }
  // Stable, as JavaScript's sort is: tags that tie keep the order they were first seen in.
  final summary = counts.values.toList();
  mergeSort(
    summary,
    compare: (a, b) => switch (_severityRank[a.tag.color]!.compareTo(_severityRank[b.tag.color]!)) {
      0 => b.count.compareTo(a.count),
      final order => order,
    },
  );
  return summary;
});

/// The time abroad for the check of [trip], from the outbound trip it is
/// linked to, which [readTrip] finds; null when it isn't known.
int? _hoursAwayFor(Trip trip, Trip? Function(String id) readTrip) => switch (trip.outboundTripId) {
  final id? => hoursAway(trip, readTrip(id)),
  null => null,
};

/// The result stored for the trip while its bags, items and time abroad are
/// as they were when it ran; null when there is none or the trip has no bags.
final cachedCustomsAnalysisProvider = Provider.family<CustomsAnalysisResult?, String>((ref, tripId) {
  watchRecords(ref, [StorageKeys.customsCache]);
  final trip = ref.watch(tripProvider(tripId));
  final luggages = ref.watch(tripLuggagesProvider(tripId));
  if (trip == null || luggages.isEmpty) return null;
  final hours = _hoursAwayFor(trip, (id) => ref.watch(tripProvider(id)));
  final hash = computeTripContentHash(trip, luggages, release: ref.watch(appReleaseProvider) ?? '', hoursAway: hours);
  return ref.watch(customsAdvisorProvider).getCachedCustomsAnalysis(tripId, hash);
});

/// The check shown in the sheet: its result, and whether it is running.
@immutable
class CustomsFlowState {
  const CustomsFlowState({this.analysis, this.analyzing = false});

  final CustomsAnalysisResult? analysis;
  final bool analyzing;
}

/// Runs the trip's customs check, reusing the stored result while nothing
/// it depends on has changed. It lives while the trip page or the sheet
/// shows it.
class CustomsFlow extends Notifier<CustomsFlowState> {
  CustomsFlow(this.tripId);

  final String tripId;

  @override
  CustomsFlowState build() => const CustomsFlowState();

  /// Shows the stored result for the trip, or runs the check and stores
  /// what it found. [forceRefresh] runs it even when a stored result fits.
  Future<void> run({bool forceRefresh = false}) async {
    final trip = ref.read(tripProvider(tripId));
    if (trip == null) return;
    final luggages = ref.read(tripLuggagesProvider(tripId));
    final advisor = ref.read(customsAdvisorProvider);
    final hours = _hoursAwayFor(trip, (id) => ref.read(tripProvider(id)));
    final hash = computeTripContentHash(trip, luggages, release: ref.read(appReleaseProvider) ?? '', hoursAway: hours);
    final cached = advisor.getCachedCustomsAnalysis(tripId, hash);
    if (!forceRefresh && cached != null) {
      state = CustomsFlowState(analysis: cached);
      return;
    }
    state = CustomsFlowState(analysis: state.analysis, analyzing: true);
    try {
      final shown = Future<void>.delayed(customsMinAnalysis);
      final result = await advisor.analyzeTripCustoms(trip, luggages, hoursAway: hours);
      await shown;
      advisor.setCachedCustomsAnalysis(tripId, hash, result);
      if (ref.mounted) state = CustomsFlowState(analysis: result);
    } catch (_) {
      if (ref.mounted) state = CustomsFlowState(analysis: state.analysis);
      rethrow;
    }
  }
}

final customsFlowProvider = NotifierProvider.autoDispose.family<CustomsFlow, CustomsFlowState, String>(CustomsFlow.new);

/// The trip's items, in bag order, for the sheet's analysis animation.
List<Product> tripProducts(List<Luggage> luggages) => [for (final luggage in luggages) ...luggage.products];

/// Items counted with their quantities.
int itemTotal(List<Product> products) => products.fold(0, (sum, p) => sum + p.quantity);
