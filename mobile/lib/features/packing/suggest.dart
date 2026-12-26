/// Writes a packing list on the phone, from where the trip goes, how long
/// it is, what the weather there is usually like and what is planned.
///
/// Fixed rules, so the same trip always gives the same list. It says nothing
/// about visas, vaccines or customs, which it can't know.
library;

import 'dart:math' as math;

import '../../utils/climate.dart';
import '../../utils/item_match.dart';
import '../../utils/trip_time.dart';
import 'plugs.dart';
import 'types.dart';

/// What the traveller plans to do.
enum Plan {
  beach('Beach'),
  city('City'),
  hiking('Hiking'),
  snow('Snow sports'),
  business('Business'),
  formal('Formal event'),
  camping('Camping'),
  family('Family visit');

  const Plan(this.label);

  final String label;
}

/// The plans, in the order they are offered.
const plans = Plan.values;

/// Clothes are listed for a week at most: after that they are washed.
const _mostDays = 7;

class SuggestInput {
  const SuggestInput({
    required this.nights,
    this.plans = const [],
    this.children = false,
    this.cabinOnly = false,
    this.country,
    this.originCountry,
    this.weather,
  });

  /// Where the trip goes and starts, as ISO country codes.
  final String? country;
  final String? originCountry;

  /// The usual weather there, or null when the place or the date isn't known.
  final UsualWeather? weather;

  final int nights;
  final List<Plan> plans;
  final bool children;
  final bool cabinOnly;
}

class PackingSuggestion {
  const PackingSuggestion({required this.summary, required this.items, required this.tips});

  final String summary;
  final List<NewPackingItem> items;
  final List<String> tips;
}

/// How warm it gets by day. Mild when nothing is known.
enum _Heat { cold, cool, mild, warm, hot }

_Heat _heat(UsualWeather? weather) => switch (weather?.highC) {
  null => _Heat.mild,
  < 7 => _Heat.cold,
  < 14 => _Heat.cool,
  < 21 => _Heat.mild,
  < 27 => _Heat.warm,
  _ => _Heat.hot,
};

/// The items so far, one entry per kind: a second mention keeps the larger
/// quantity and the first reason.
class _Items {
  final _byName = <String, NewPackingItem>{};

  void add(PackingCategory category, String name, {int quantity = 1, String? reason}) {
    final key = nameKey(name);
    final had = _byName[key];
    _byName[key] = NewPackingItem(
      name: had?.name ?? name,
      quantity: math.max(quantity, had?.quantity ?? 1),
      category: had?.category ?? category,
      reason: had?.reason ?? reason,
    );
  }

  List<NewPackingItem> get list => [
    for (final category in packingCategories)
      for (final item in _byName.values)
        if (item.category == category) item,
  ];
}

const _documents = PackingCategory.documents;
const _clothing = PackingCategory.clothing;
const _toiletries = PackingCategory.toiletries;
const _health = PackingCategory.health;
const _electronics = PackingCategory.electronics;
const _gear = PackingCategory.gear;
const _kids = PackingCategory.kids;
const _other = PackingCategory.other;

/// The list for a trip.
PackingSuggestion suggestPackingList(SuggestInput input) {
  final items = _Items();
  final heat = _heat(input.weather);
  final low = input.weather?.lowC;
  final rain = input.weather?.rainMm ?? 0;
  final wet = rain >= 40;
  final days = math.min(input.nights + 1, _mostDays);
  final cabin = input.cabinOnly;
  final going = input.plans.toSet();
  final abroad = input.country == null || input.originCountry == null || input.country != input.originCountry;
  // Too cool to swim outdoors: a swimsuit for the pool, and none of the rest.
  final swimming = going.contains(Plan.beach) && heat.index >= _Heat.mild.index;
  final sunny = swimming || heat.index >= _Heat.warm.index;
  int part(double share, {int most = _mostDays}) => (days * share).ceil().clamp(1, most);

  items
    ..add(_documents, abroad ? 'Passport' : 'ID card')
    ..add(_documents, 'Payment card')
    ..add(_documents, 'Travel insurance details')
    ..add(_electronics, 'Phone charger')
    ..add(_electronics, 'Power bank', reason: 'Goes in the cabin, never in a checked bag')
    ..add(_electronics, 'Headphones')
    ..add(_health, 'Everyday medicines', reason: 'In the bag that stays with you');

  final plug = plugAdvice(from: input.originCountry, to: input.country);
  if (abroad && plug.needsAdapter != false) {
    items.add(
      _electronics,
      'Travel adapter',
      reason: plug.types.isEmpty ? 'Check which sockets they have there' : 'Sockets there are usually ${plug.types}',
    );
  }

  // Toiletries, small enough for the cabin when that is all there is.
  items
    ..add(_toiletries, 'Toothbrush')
    ..add(_toiletries, cabin ? 'Travel-size toothpaste' : 'Toothpaste')
    ..add(_toiletries, 'Deodorant')
    ..add(_toiletries, cabin ? 'Travel-size shampoo' : 'Shampoo')
    ..add(_toiletries, 'Hairbrush');
  if (cabin) {
    items.add(_toiletries, 'Clear bag for liquids', reason: 'Most airports let through 100 ml at most per container');
  } else {
    items.add(_toiletries, 'Shower gel');
  }

  // Clothes, for the days away and the weather there.
  items
    ..add(_clothing, 'Underwear', quantity: days)
    ..add(_clothing, heat == _Heat.cold ? 'Warm socks' : 'Socks', quantity: heat == _Heat.hot ? part(0.5) : days)
    ..add(_clothing, 'Pyjamas')
    ..add(
      _clothing,
      'T-shirt',
      quantity: switch (heat) {
        _Heat.hot || _Heat.warm => days,
        _Heat.mild => part(0.7, most: 5),
        _Heat.cool || _Heat.cold => part(0.5, most: 4),
      },
    )
    ..add(_clothing, 'Trousers', quantity: heat == _Heat.hot ? 1 : math.min(1 + days ~/ 4, cabin ? 2 : 3))
    ..add(_clothing, 'Comfortable walking shoes');
  if (heat.index >= _Heat.warm.index) items.add(_clothing, 'Shorts', quantity: part(0.4, most: 3));
  switch (heat) {
    case _Heat.hot || _Heat.warm:
      if (low == null || low < 18) items.add(_clothing, 'Light jumper', reason: low == null ? null : 'Evenings drop to about $low °C');
    case _Heat.mild:
      items
        ..add(_clothing, 'Jumper', quantity: days > 3 && !cabin ? 2 : 1)
        ..add(_clothing, 'Light jacket');
    case _Heat.cool:
      items
        ..add(_clothing, 'Long-sleeved top', quantity: part(0.5, most: 4))
        ..add(_clothing, 'Jumper', quantity: days > 3 && !cabin ? 2 : 1)
        ..add(_clothing, 'Warm jacket', reason: cabin ? 'Wear it on the plane to save room' : null);
    case _Heat.cold:
      items
        ..add(_clothing, 'Winter coat', reason: cabin ? 'Wear it on the plane to save room' : null)
        ..add(_clothing, 'Thermal base layer', quantity: 2)
        ..add(_clothing, 'Jumper', quantity: cabin ? 1 : 2)
        ..add(_clothing, 'Boots')
        ..add(_toiletries, 'Lip balm');
  }
  if (heat == _Heat.cold || (low != null && low <= 2)) {
    items
      ..add(_clothing, 'Woolly hat', reason: low == null ? null : 'Nights are around $low °C')
      ..add(_clothing, 'Gloves')
      ..add(_clothing, 'Scarf');
  }
  if (wet && heat != _Heat.cold) {
    items.add(_gear, 'Umbrella', reason: 'It often rains there then');
    if (rain >= 90 && heat != _Heat.hot) items.add(_clothing, 'Rain jacket', reason: 'It often rains there then');
  }
  if (sunny) {
    items
      ..add(_toiletries, cabin ? 'Travel-size sun cream' : 'Sun cream')
      ..add(_gear, 'Sunglasses')
      ..add(_clothing, 'Sun hat');
  }
  if (heat == _Heat.hot && rain >= 90) items.add(_health, 'Insect repellent', reason: 'It is hot and wet there then');
  items.add(_gear, 'Water bottle', reason: 'Empty until you are through security');

  for (final plan in Plan.values.where(going.contains)) {
    _addPlan(items, plan, swimming: swimming, cabin: cabin, days: days, part: part);
  }
  if (input.children) {
    items
      ..add(_kids, "Children's clothes", quantity: days, reason: 'Sets, for each child')
      ..add(_kids, "Children's pyjamas", quantity: 2)
      ..add(_kids, 'Favourite toy')
      ..add(_kids, 'Books or games for the journey')
      ..add(_kids, 'Snacks for the journey')
      ..add(_kids, 'Wipes')
      ..add(_health, "Children's medicines");
    if (heat.index <= _Heat.cool.index) items.add(_kids, "Children's warm coat");
    if (swimming) items.add(_kids, "Children's swimsuit", quantity: 2);
    if (sunny) items.add(_kids, "Children's sun hat");
  }

  return PackingSuggestion(
    summary: _summary(input, heat, wet: wet, washing: input.nights + 1 > _mostDays),
    items: items.list,
    tips: [
      if (input.nights + 1 > _mostDays) 'The clothes last a week, so plan to wash some about once a week.',
      if (abroad && (plug.needsAdapter ?? false)) 'Sockets there are usually ${plug.types}, so your plugs need an adapter.',
      if (going.contains(Plan.beach) && !swimming) "It's usually too cool to swim outdoors then, so there's only a swimsuit for the pool.",
      if (going.contains(Plan.camping))
        cabin
            ? 'Tents, pegs and knives may not pass cabin security. Check with the airline, or rent them there.'
            : "Gas canisters and lighter fuel can't fly at all. Buy them there.",
      if (cabin && going.contains(Plan.snow)) "Skis, poles and a helmet won't fit a cabin bag. Rent them there.",
    ].take(4).toList(),
  );
}

void _addPlan(
  _Items items,
  Plan plan, {
  required bool swimming,
  required bool cabin,
  required int days,
  required int Function(double share, {int most}) part,
}) {
  switch (plan) {
    case Plan.beach:
      items.add(_clothing, 'Swimsuit', quantity: swimming && days > 2 ? 2 : 1);
      if (!swimming) return;
      items
        ..add(_clothing, 'Sandals')
        ..add(_gear, cabin ? 'Quick-dry towel' : 'Beach towel');
      if (cabin) return;
      items
        ..add(_gear, 'Beach bag')
        ..add(_toiletries, 'After-sun')
        ..add(_electronics, 'Waterproof phone pouch');
    case Plan.city:
      items
        ..add(_gear, 'Day bag')
        ..add(_clothing, 'Smart outfit', reason: 'For a restaurant or a show');
    case Plan.hiking:
      items
        ..add(_clothing, 'Hiking boots', reason: cabin ? 'Wear them on the plane to save room' : null)
        ..add(_clothing, 'Hiking socks', quantity: part(0.5, most: 4))
        ..add(_clothing, 'Quick-dry trousers', quantity: cabin ? 1 : 2)
        ..add(_clothing, 'Fleece')
        ..add(_clothing, 'Rain jacket', reason: 'Weather turns fast in the hills')
        ..add(_gear, 'Daypack')
        ..add(_gear, 'Head torch')
        ..add(_health, 'First aid kit')
        ..add(_health, 'Blister plasters');
    case Plan.snow:
      items
        ..add(_clothing, 'Ski jacket')
        ..add(_clothing, 'Ski trousers')
        ..add(_clothing, 'Thermal base layer', quantity: 2)
        ..add(_clothing, 'Ski socks', quantity: part(0.5, most: 4))
        ..add(_clothing, 'Ski gloves')
        ..add(_clothing, 'Neck warmer')
        ..add(_gear, 'Goggles')
        ..add(_toiletries, cabin ? 'Travel-size sun cream' : 'Sun cream', reason: 'Snow throws the sun back at you')
        ..add(_toiletries, 'Lip balm');
      if (!cabin) items.add(_gear, 'Helmet');
    case Plan.business:
      items
        ..add(_clothing, 'Suit')
        ..add(_clothing, 'Shirt', quantity: part(0.6, most: 5))
        ..add(_clothing, 'Belt')
        ..add(_clothing, 'Smart shoes')
        ..add(_electronics, 'Laptop')
        ..add(_electronics, 'Laptop charger')
        ..add(_other, 'Notebook')
        ..add(_other, 'Pen');
    case Plan.formal:
      items
        ..add(_clothing, 'Formal outfit')
        ..add(_clothing, 'Smart shoes')
        ..add(_other, 'Card or gift', reason: 'If it is a celebration');
    case Plan.camping:
      items
        ..add(_gear, 'Sleeping bag')
        ..add(_gear, 'Sleeping mat')
        ..add(_gear, 'Head torch')
        ..add(_gear, 'Quick-dry towel')
        ..add(_health, 'First aid kit')
        ..add(_health, 'Insect repellent');
      if (cabin) return;
      items
        ..add(_gear, 'Tent')
        ..add(_gear, 'Cooking set')
        ..add(_gear, 'Cutlery');
    case Plan.family:
      items.add(_other, 'Gifts for the family');
  }
}

String _summary(SuggestInput input, _Heat heat, {required bool wet, required bool washing}) {
  final known = input.weather != null;
  final weather = switch (heat) {
    _Heat.cold => 'Cold',
    _Heat.cool => 'Cool',
    _Heat.mild => 'Mild',
    _Heat.warm => 'Warm',
    _Heat.hot => 'Hot',
  };
  final rain = heat == _Heat.cold ? (wet ? ', with snow or rain' : '') : (wet ? ', with rain likely' : '');
  final days = input.nights + 1;
  final clothes = washing ? 'a week of clothes to wash and wear again' : 'clothes for $days days';
  final what = [if (input.plans.isNotEmpty) 'what your plans need', if (input.children) "the children's things"];
  final extra = what.isEmpty ? '' : ', plus ${what.join(' and ')}';
  return '${known ? '$weather days$rain' : 'Planned for mild weather'}: $clothes$extra${input.cabinOnly ? ', kept light for the cabin' : ''}.';
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// The weather a list was written for, in a sentence: "Lisbon in November is
/// usually 11 to 18 °C, with rain often."
String weatherLine(UsualWeather weather, {required String place, required List<int> months}) {
  final when = switch (months) {
    [final only] => _monthNames[only - 1],
    [final first, final second] => '${_monthNames[first - 1]} and ${_monthNames[second - 1]}',
    [final first, ..., final last] => '${_monthNames[first - 1]} to ${_monthNames[last - 1]}',
    [] => '',
  };
  final wet = switch (weather.rainMm) {
    < 10 => 'hardly any rain',
    < 40 => 'a little rain',
    < 90 => 'some rain',
    < 160 => 'rain often',
    _ => 'a lot of rain',
  };
  return '$place in $when is usually ${weather.lowC} to ${weather.highC} °C, with $wet.';
}

/// Whole nights between two flights, each dated on its own airport's
/// clock, in [fromZone] and [toZone] ([flightDate]), or null when either is
/// missing or they are out of order.
int? nightsBetween(String? fromIso, String? toIso, {String? fromZone, String? toZone, String? phone}) {
  final from = flightDate(fromIso, zone: fromZone, phone: phone);
  final to = flightDate(toIso, zone: toZone, phone: phone);
  if (from == null || to == null) return null;
  final nights = (DateTime.parse('${to}T00:00:00Z').difference(DateTime.parse('${from}T00:00:00Z')).inHours / 24).round();
  return nights > 0 ? nights : null;
}
