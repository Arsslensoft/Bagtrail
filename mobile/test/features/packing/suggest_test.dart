import 'package:bagtrail/features/packing/plugs.dart';
import 'package:bagtrail/features/packing/suggest.dart';
import 'package:bagtrail/features/packing/types.dart';
import 'package:bagtrail/utils/climate.dart';
import 'package:bagtrail/utils/item_match.dart';
import 'package:flutter_test/flutter_test.dart';

const _hot = UsualWeather(lowC: 24, highC: 32, rainMm: 4);
const _mild = UsualWeather(lowC: 11, highC: 18, rainMm: 100);
const _cold = UsualWeather(lowC: -8, highC: -1, rainMm: 50);

PackingSuggestion _suggest({
  int nights = 6,
  List<Plan> plans = const [],
  UsualWeather? weather = _mild,
  bool children = false,
  bool cabinOnly = false,
  String? from = 'FR',
  String? to = 'PT',
}) => suggestPackingList(
  SuggestInput(country: to, originCountry: from, weather: weather, nights: nights, plans: plans, children: children, cabinOnly: cabinOnly),
);

Map<String, int> _quantities(PackingSuggestion list) => {for (final item in list.items) item.name: item.quantity};

void main() {
  group('suggestPackingList', () {
    test('always has the papers, a charger and everyday medicines', () {
      for (final weather in [null, _hot, _mild, _cold]) {
        for (final cabinOnly in [false, true]) {
          expect(
            _quantities(_suggest(weather: weather, cabinOnly: cabinOnly)).keys,
            containsAll(['Passport', 'Payment card', 'Phone charger', 'Everyday medicines']),
          );
        }
      }
    });

    test('asks for an ID card, and no adapter, for a trip in one country', () {
      final names = _quantities(_suggest(from: 'FR', to: 'FR')).keys;

      expect(names, contains('ID card'));
      expect(names, isNot(contains('Passport')));
      expect(names, isNot(contains('Travel adapter')));
    });

    test('packs for the beach where it is hot, without a coat', () {
      final list = _quantities(_suggest(plans: [Plan.beach], weather: _hot));

      expect(list, containsPair('Swimsuit', 2));
      expect(list.keys, containsAll(['Sandals', 'Beach towel', 'Sun cream', 'Sun hat', 'Shorts']));
      for (final warm in ['Winter coat', 'Warm jacket', 'Light jacket', 'Jumper', 'Gloves', 'Umbrella']) {
        expect(list.keys, isNot(contains(warm)));
      }
    });

    test('keeps only a swimsuit for a beach trip in the cold, and says why', () {
      final list = _suggest(plans: [Plan.beach], weather: _cold);

      expect(_quantities(list), containsPair('Swimsuit', 1));
      expect(_quantities(list).keys, isNot(contains('Beach towel')));
      expect(list.tips.join(), contains('too cool to swim outdoors'));
    });

    test('packs ski clothes and warm layers for snow', () {
      final list = _quantities(_suggest(plans: [Plan.snow], weather: _cold));

      expect(
        list.keys,
        containsAll(['Ski jacket', 'Ski trousers', 'Goggles', 'Helmet', 'Winter coat', 'Gloves', 'Woolly hat', 'Lip balm']),
      );
      expect(list.keys, isNot(contains('Shorts')));
    });

    test('leaves out what no cabin bag takes, and keeps liquids small', () {
      final list = _suggest(plans: [Plan.snow, Plan.camping], weather: _cold, cabinOnly: true);
      final names = _quantities(list).keys;

      expect(names, containsAll(['Clear bag for liquids', 'Travel-size toothpaste', 'Travel-size shampoo', 'Travel-size sun cream']));
      for (final big in ['Shampoo', 'Toothpaste', 'Sun cream', 'Shower gel', 'Helmet', 'Tent', 'Cutlery']) {
        expect(names, isNot(contains(big)));
      }
      expect(list.tips.join(' '), allOf(contains('Rent them there'), contains('cabin security')));
    });

    test('adds the children’s things only when children come', () {
      final without = _suggest(plans: [Plan.beach], weather: _hot);
      final withThem = _suggest(plans: [Plan.beach], weather: _hot, children: true);

      expect(without.items.where((item) => item.category == PackingCategory.kids), isEmpty);
      expect(
        _quantities(withThem).keys,
        containsAll(["Children's clothes", "Children's swimsuit", "Children's sun hat", "Children's medicines", 'Favourite toy']),
      );
      expect(withThem.summary, contains("the children's things"));
    });

    test('lists clothes for the days away, and never for more than a week', () {
      expect(_quantities(_suggest(nights: 1))['Underwear'], 2);
      expect(_quantities(_suggest(nights: 6))['Underwear'], 7);

      final long = _suggest(nights: 30, plans: Plan.values, children: true);
      for (final item in long.items) {
        expect(item.quantity, lessThanOrEqualTo(7), reason: item.name);
      }
      expect(long.tips.first, contains('wash some about once a week'));
      expect(_suggest(nights: 6).tips.join(), isNot(contains('wash')));
    });

    test('says when to expect rain, and packs for it', () {
      final wet = _suggest(weather: _mild);

      expect(wet.summary, startsWith('Mild days, with rain likely: clothes for 7 days'));
      expect(_quantities(wet).keys, containsAll(['Umbrella', 'Rain jacket']));
      expect(_quantities(_suggest(weather: _hot)).keys, isNot(contains('Umbrella')));
    });

    test('plans for mild weather when it is not known', () {
      final list = _suggest(weather: null, from: null, to: null);

      expect(list.summary, startsWith('Planned for mild weather: '));
      expect(_quantities(list).keys, containsAll(['Light jacket', 'Jumper', 'Travel adapter']));
    });

    test('has one entry per kind, a sensible length and at most four tips, whatever is chosen', () {
      for (final weather in [null, _hot, _mild, _cold]) {
        for (final plans in [
          <Plan>[],
          for (final plan in Plan.values) [plan],
          Plan.values,
        ]) {
          for (final cabinOnly in [false, true]) {
            for (final children in [false, true]) {
              final list = _suggest(weather: weather, plans: plans, cabinOnly: cabinOnly, children: children, nights: 9);
              final keys = [for (final item in list.items) nameKey(item.name)];
              expect(keys.toSet(), hasLength(keys.length));
              expect(keys.length, inInclusiveRange(20, plans.length > 1 ? 80 : 45), reason: '$plans, $weather');
              expect(list.tips.length, lessThanOrEqualTo(4));
            }
          }
        }
      }
    });

    test('says nothing about visas, vaccines or customs', () {
      final list = _suggest(plans: Plan.values, children: true, nights: 20, from: 'GB', to: 'US');
      final text = [list.summary, ...list.tips, for (final item in list.items) '${item.name} ${item.reason}'].join(' ').toLowerCase();

      expect(text, isNot(matches(RegExp('visa|vaccin|customs|declare|allowance'))));
    });
  });

  group('plugAdvice', () {
    test('needs no adapter where the plugs from home fit', () {
      expect(plugAdvice(from: 'FR', to: 'PT').needsAdapter, isFalse);
      expect(plugAdvice(from: 'US', to: 'JP').needsAdapter, isFalse);
      expect(plugAdvice(from: 'TN', to: 'FR').needsAdapter, isFalse);
    });

    test('needs one where they do not, and names the sockets', () {
      final uk = plugAdvice(from: 'FR', to: 'GB');
      expect((uk.needsAdapter, uk.types), (true, 'type G'));
      expect(plugAdvice(from: 'GB', to: 'FR').types, 'types C and E');
      // A French plug's round earth pin has no place in an Italian or Swiss socket.
      expect(plugAdvice(from: 'FR', to: 'CH').needsAdapter, isTrue);
    });

    test('does not guess for a country it does not know', () {
      expect(plugAdvice(from: 'FR', to: 'ZZ').needsAdapter, isNull);
      expect(plugAdvice(to: 'GB').needsAdapter, isNull);
      expect(plugAdvice(from: 'FR').needsAdapter, isNull);
    });
  });

  group('weatherLine', () {
    test('says how warm and wet the months usually are', () {
      expect(weatherLine(_mild, place: 'Lisbon', months: [11]), 'Lisbon in November is usually 11 to 18 °C, with rain often.');
      expect(
        weatherLine(_hot, place: 'Dubai', months: [12, 1]),
        'Dubai in December and January is usually 24 to 32 °C, with hardly any rain.',
      );
      expect(weatherLine(_cold, place: 'Oslo', months: [11, 12, 1]), startsWith('Oslo in November to January is usually -8 to -1 °C'));
    });
  });

  group('nightsBetween', () {
    test('counts calendar nights, or nothing for missing or backwards dates', () {
      expect(nightsBetween('2026-11-02T08:00:00', '2026-11-09T22:30:00'), 7);
      expect(nightsBetween('2026-11-02T08:00:00', null), isNull);
      expect(nightsBetween('2026-11-09T08:00:00', '2026-11-02T08:00:00'), isNull);
    });

    test("dates each flight on its own airport's clock", () {
      // Out of Paris on the evening of the 2nd; back from Tokyo at 00:30 on the 9th, Tokyo time, still the 8th in Paris.
      const out = '2026-11-02T18:00:00.000Z';
      const back = '2026-11-08T15:30:00.000Z';
      expect(nightsBetween(out, back, fromZone: 'Europe/Paris', toZone: 'Asia/Tokyo', phone: 'Europe/Paris'), 7);
      expect(nightsBetween(out, back, phone: 'Europe/Paris'), 6);
    });
  });
}
