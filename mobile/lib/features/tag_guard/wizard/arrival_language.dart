import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/trips_repository.dart';
import '../../../utils/airports.dart';
import '../i18n.dart';

/// The language most likely spoken at the border where the trip lands
/// (`useArrivalLanguage`); English until it is known. The built-in airport
/// table answers at once; other airports are looked up online, and cached.
final arrivalLanguageProvider = Provider.autoDispose.family<Lang, String>((ref, tripId) {
  final code = ref.watch(tripProvider(tripId).select((trip) => trip?.toAirportCode))?.trim().toUpperCase();
  if (code == null || code.isEmpty) return Lang.en;
  final info = resolveAirportCode(code) ?? ref.watch(airportInfoProvider(code)).value;
  // Online lookups name the country; its code, when known, covers more spellings.
  return info == null ? Lang.en : languageForCountry(info.countryCode ?? info.country);
});
