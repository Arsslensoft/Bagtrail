import 'dart:io';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/customs/advisor.dart';
import 'package:bagtrail/features/customs/item_reader.dart';
import 'package:bagtrail/features/customs/rates.dart';
import 'package:bagtrail/features/customs/rules.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

final _now = DateTime.utc(2026, 10, 12);

Trip _trip({String? name, String? from, String? to, TripDirection? direction}) => makeTrip(
  name: name ?? 'Summer in Lisbon',
  change: (t) => t.copyWith(fromAirportCode: from, toAirportCode: to, direction: direction),
);

Product _product({String id = 'product-1', required String name, String? brand, String? description, int quantity = 1}) => makeProduct(
  id: id,
  name: name,
  quantity: quantity,
  change: (p) => p.copyWith(brand: brand, description: description),
);

void main() {
  late RecordStore store;

  setUp(() => store = RecordStore.memory({StorageKeys.customsCache: '{}'}));

  final rules = RuleSet([for (final id in ruleFileIds) Region.parse(File('assets/customs/$id.json').readAsStringSync())]);
  final rates = Rates.parse(File('assets/rates.json').readAsStringSync());
  final airports = AirportTable.parse(File('assets/airports.txt').readAsStringSync());

  CustomsAdvisor advisor() =>
      CustomsAdvisor(store, airports: (code) async => airports[code], rules: () async => rules, rates: () async => rates, now: () => _now);

  List<String> tagIds(String name, [String? destination, String? brand, String? description]) => [
    for (final tag in customsTagsOf(const ItemReader().read(_product(name: name, brand: brand, description: description)), destination))
      tag.id,
  ];

  group('customsTagsOf', () {
    for (final (name, expected) in [
      ('Paracetamol', ['declare', 'medicine']),
      ('Dark chocolate', ['declare', 'biosecurity']),
      ('Vodka', ['declare', 'duty']),
      ('Power bank 20000mAh', ['battery']),
      ('Laptop', ['battery', 'valuation']),
      ('Diamond necklace', ['valuation']),
      ('USB cable', <String>[]),
    ]) {
      test('tags $name as $expected', () => expect(tagIds(name), expected));
    }

    // Each holds a keyword inside a longer word: port, oat, egg, oil, gin and ale.
    for (final name in ['Passport', 'Coat', 'Leggings', 'Toiletries bag', 'Charging cable', 'Bathroom scale', 'Female adapter']) {
      test('matches whole words only, so $name has no tags', () => expect(tagIds(name), isEmpty));
    }

    for (final (name, expected) in [
      ('2 bottles of gin', ['declare', 'duty']),
      ('Port wine', ['declare', 'duty']),
      ('Pale ale', ['declare', 'duty']),
      ('Eggs', ['declare', 'biosecurity']),
      ('Tomatoes', ['declare', 'biosecurity']),
      ('Spare batteries', ['battery']),
      ('E-cigarettes', ['declare', 'duty']),
      ('Nasal spray', ['declare', 'medicine']),
    ]) {
      test('finds a keyword as a word, in the plural or as several words, so tags $name as $expected', () {
        expect(tagIds(name), expected);
      });
    }

    for (final (name, expected) in [
      // Cosmetics
      ('Face cream', <String>[]),
      ('Body butter', <String>[]),
      ('Cleansing milk', <String>[]),
      ('Shower jelly', <String>[]),
      ('Hair oil', <String>[]),
      ('Hair serum', <String>[]),
      ('Face serum', <String>[]),
      // Brands
      ('Apple Watch', ['valuation']),
      ('Old Spice deodorant', <String>[]),
      // Household items
      ('Tea towel', <String>[]),
      ('Rice cooker', <String>[]),
      ('Bean bag', <String>[]),
      // Medicines
      ('Hydrocortisone cream', ['declare', 'medicine']),
      ('Medicated cream', ['declare', 'medicine']),
    ]) {
      test('reads a food or medicine word in a phrase that means something else, so tags $name as $expected', () {
        expect(tagIds(name), expected);
      });
    }

    for (final name in [
      'Butter',
      'Peanut butter',
      'Olive oil',
      'Apples',
      'Green tea',
      'Basmati rice',
      'Baby milk',
      'Coconut oil',
      'Milk powder',
      'Sun-dried tomatoes',
    ]) {
      test('still finds food in $name', () => expect(tagIds(name), contains('biosecurity')));
    }

    test('matches the brand and description as well as the name', () {
      expect(tagIds('Mystery jar', null, 'Acme', 'Raw honey'), ['declare', 'biosecurity']);
    });

    test('adds strict quarantine for food going to Australia or New Zealand', () {
      expect(tagIds('Dark chocolate', 'au'), contains('strict-quarantine'));
      expect(tagIds('Dark chocolate', 'NZ'), contains('strict-quarantine'));
      expect(tagIds('Dark chocolate', 'FR'), isNot(contains('strict-quarantine')));
      expect(tagIds('Vodka', 'AU'), isNot(contains('strict-quarantine')));
    });

    test('gives each tag a label and colour', () {
      expect(customsTagsOf(const ItemReader().read(_product(name: 'Vodka'))), const [
        ProductCustomsTag(id: 'declare', label: 'Declare', color: CustomsTagColor.error),
        ProductCustomsTag(id: 'duty', label: 'Duty Limit', color: CustomsTagColor.warning),
      ]);
    });
  });

  group('computeTripContentHash', () {
    final trip = _trip(from: 'LHR', to: 'SYD');
    final bags = [
      makeLuggage(
        id: 'b',
        products: [
          _product(id: 'p2', name: 'Tea'),
          _product(id: 'p1', name: 'Gin'),
        ],
      ),
      makeLuggage(
        id: 'a',
        products: [_product(id: 'p3', name: 'Socks')],
      ),
    ];

    /// [bags] with the first item of the first bag changed.
    List<Luggage> withFirst(Product Function(Product p) change) => [
      bags[0].copyWith(products: [change(bags[0].products[0]), bags[0].products[1]]),
      bags[1],
    ];

    test('does not depend on the order of bags or products', () {
      final shuffled = [bags[1], bags[0].copyWith(products: bags[0].products.reversed.toList())];

      expect(computeTripContentHash(trip, shuffled), computeTripContentHash(trip, bags));
    });

    test('changes when the destination or a quantity changes', () {
      final base = computeTripContentHash(trip, bags);

      expect(computeTripContentHash(trip.copyWith(toAirportCode: 'AKL'), bags), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(quantity: 2))), isNot(base));
    });

    test("changes with the app's release, the direction and what the allowance check reads", () {
      final base = computeTripContentHash(trip, bags);

      expect(computeTripContentHash(trip, bags, release: '1.4.0'), isNot(base));
      expect(computeTripContentHash(trip.copyWith(direction: TripDirection.incoming), bags), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(value: 12.0, currency: 'EUR'))), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(boughtOnTrip: true))), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(volumeMl: 700.0))), isNot(base));
    });

    test('changes with the brand, the description and the pack size, which the checks read too', () {
      final base = computeTripContentHash(trip, bags);

      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(brand: 'Twinings'))), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(description: 'Loose leaf'))), isNot(base));
      expect(computeTripContentHash(trip, withFirst((p) => p.copyWith(netContent: '250 g'))), isNot(base));
      expect(
        computeTripContentHash(trip, withFirst((p) => p.copyWith(brand: 'a', description: 'b'))),
        isNot(computeTripContentHash(trip, withFirst((p) => p.copyWith(brand: 'a:b')))),
      );
    });

    test('stays the same for a trip with no time abroad, and changes with the time abroad', () {
      final base = computeTripContentHash(trip, bags);

      expect(computeTripContentHash(trip, bags, hoursAway: null), base);
      expect(computeTripContentHash(trip, bags, hoursAway: 30), isNot(base));
      expect(computeTripContentHash(trip, bags, hoursAway: 30), isNot(computeTripContentHash(trip, bags, hoursAway: 31)));
    });

    test('writes whole numbers without a decimal point', () {
      final hash = computeTripContentHash(trip, withFirst((p) => p.copyWith(value: 12.0, currency: 'EUR', volumeMl: 700.0)));

      expect(hash, 'device:|Summer in Lisbon|LHR|SYD|::p3:Socks:1:::0:;p1:Gin:1:::0:,p2:Tea:1:12:EUR:0:700');
    });
  });

  group('hoursAway', () {
    // Left JFK at 08:00 UTC on 1 November.
    final outbound = makeTrip(
      id: 'out',
      change: (t) => t.copyWith(direction: TripDirection.outgoing, fromAirportCode: 'JFK', departureAt: '2026-11-01T08:00:00.000Z'),
    );
    Trip back({String? departureAt, String? arrivalAt, String? outboundTripId = 'out', TripDirection direction = TripDirection.incoming}) =>
        makeTrip(
          id: 'back',
          change: (t) => t.copyWith(
            direction: direction,
            toAirportCode: 'JFK',
            outboundTripId: outboundTripId,
            departureAt: departureAt,
            arrivalAt: arrivalAt,
          ),
        );

    test('counts from leaving on the outbound flight to landing back', () {
      expect(hoursAway(back(departureAt: '2026-11-02T06:00:00.000Z', arrivalAt: '2026-11-02T14:00:00.000Z'), outbound), 30);
    });

    test('counts to the return departure when its landing time is unknown', () {
      expect(hoursAway(back(departureAt: '2026-11-02T06:00:00.000Z'), outbound), 22);
    });

    test('rounds down, and counts from a delayed outbound flight', () {
      expect(hoursAway(back(arrivalAt: '2026-11-02T14:59:00.000Z'), outbound), 30);
      final delayed = outbound.copyWith(estimatedDepartureAt: '2026-11-01T10:00:00.000Z');
      expect(hoursAway(back(arrivalAt: '2026-11-02T14:00:00.000Z'), delayed), 28);
    });

    for (final (label, Trip trip, Trip? from) in [
      ('a linked trip with neither return time', back(), outbound),
      ('a return trip with no link', back(arrivalAt: '2026-11-02T14:00:00.000Z', outboundTripId: null), outbound),
      ('a trip linked to another trip', back(arrivalAt: '2026-11-02T14:00:00.000Z', outboundTripId: 'other'), outbound),
      ('an outgoing trip', back(arrivalAt: '2026-11-02T14:00:00.000Z', direction: TripDirection.outgoing), outbound),
      ('no outbound trip', back(arrivalAt: '2026-11-02T14:00:00.000Z'), null),
      ('an outbound trip with no departure time', back(arrivalAt: '2026-11-02T14:00:00.000Z'), outbound.copyWith(departureAt: null)),
      ('a landing before the outbound departure', back(arrivalAt: '2026-10-31T14:00:00.000Z'), outbound),
    ]) {
      test('gives no time abroad for $label', () => expect(hoursAway(trip, from), isNull));
    }
  });

  group('customs analysis cache', () {
    const result = CustomsAnalysisResult(
      destinationLabel: 'Sydney',
      borderAgencyName: 'ABF',
      summary: 'ok',
      recommendations: [],
      generatedAt: '2026-10-12T00:00:00.000Z',
    );
    const other = CustomsAnalysisResult(
      destinationLabel: 'Sydney',
      borderAgencyName: 'ABF',
      summary: 'other',
      recommendations: [],
      generatedAt: '2026-10-12T00:00:00.000Z',
    );

    test('returns a stored result only while the trip content is unchanged', () {
      final customs = advisor()
        ..setCachedCustomsAnalysis('trip-1', 'hash-1', result)
        ..setCachedCustomsAnalysis('trip-2', 'hash-2', other);

      expect(customs.getCachedCustomsAnalysis('trip-1', 'hash-1')?.toJson(), result.toJson());
      expect(customs.getCachedCustomsAnalysis('trip-1', 'hash-changed'), isNull);
      expect(customs.getCachedCustomsAnalysis('trip-2', 'hash-2')?.summary, 'other');
      expect(customs.getCachedCustomsAnalysis('trip-3', 'hash-1'), isNull);
    });

    test('treats a corrupt cache as empty', () {
      store.set(StorageKeys.customsCache, '{oops');
      final customs = advisor();

      expect(customs.getCachedCustomsAnalysis('trip-1', 'hash-1'), isNull);
      expect(() => customs.setCachedCustomsAnalysis('trip-1', 'hash-1', result), returnsNormally);
    });

    test('reads a recommendation stored before topics with none, and writes none back', () {
      final stored = {
        'destinationLabel': 'Tokyo',
        'borderAgencyName': 'Japan Customs',
        'summary': 'ok',
        'recommendations': [
          {
            'severity': 'high',
            'title': "Don't bring the Adderall",
            'action': 'Leave it at home.',
            'rationale': 'Japan bans stimulant medicines.',
            'relatedItems': ['Adderall XR 20mg capsules'],
          },
        ],
        'generatedAt': '2026-10-12T00:00:00.000Z',
      };
      store.writeJson(StorageKeys.customsCache, {
        'trip-1': {'hash': 'hash-1', 'result': stored},
      });

      final result = advisor().getCachedCustomsAnalysis('trip-1', 'hash-1')!;
      expect(result.recommendations.single.topic, isNull);
      expect(result.toJson(), stored);
    });

    test('keeps the record by trip, with the hash it is for', () {
      advisor().setCachedCustomsAnalysis('trip-1', 'hash-1', result);

      expect(store.readJson(StorageKeys.customsCache), {
        'trip-1': {
          'hash': 'hash-1',
          'result': {
            'destinationLabel': 'Sydney',
            'borderAgencyName': 'ABF',
            'summary': 'ok',
            'recommendations': <Object?>[],
            'generatedAt': '2026-10-12T00:00:00.000Z',
          },
        },
      });
    });
  });

  group('analyzeTripCustoms', () {
    final packed = makeLuggage(
      name: 'Checked bag',
      products: [
        _product(id: '1', name: 'Ibuprofen'),
        _product(id: '2', name: 'Dark chocolate'),
        _product(id: '3', name: 'Vodka 70cl', quantity: 4),
        _product(id: '4', name: 'Power bank'),
        _product(id: '5', name: 'Camera'),
      ],
    );

    test('gives the destination rules, its agency and the official pages', () async {
      final result = await advisor().analyzeTripCustoms(_trip(from: 'cdg', to: 'syd'), [packed]);

      expect(result.destinationLabel, 'Sydney (SYD, AU)');
      expect(result.borderAgencyName, contains('Australian Border Force'));
      expect(result.borderAgencyUrl, startsWith('https://'));
      expect(result.summary, startsWith('Checked 5 items for arrival in Sydney. '));
      expect(result.allowance!.status, 'over');
      expect(result.allowance!.groups!.first.lines.first.items, ['Vodka 70cl']);
      final titles = [for (final rec in result.recommendations) rec.title];
      expect(titles, containsAll(['Declare all food, plant and animal items', 'Carry your prescription, for 3 months at most']));
      final cited = {for (final rec in result.recommendations) ...?rec.sources};
      expect({for (final source in result.sources!) source.id}, containsAll(cited));
      expect(result.notice, contains('not legal advice'));
      expect(result.generatedAt, '2026-10-12T00:00:00.000Z');
    });

    test('takes an incoming trip as coming home, and an outgoing one as a visit', () async {
      Future<double?> limit(TripDirection direction) async => (await advisor().analyzeTripCustoms(
        _trip(from: 'CDG', to: 'JFK', direction: direction),
        [packed],
        hoursAway: 100,
      )).allowance!.goods?.limit;
      expect(await limit(TripDirection.incoming), 800);
      expect(await limit(TripDirection.outgoing), isNull);
    });

    test('names only the items whose words match', () async {
      final result = await advisor().analyzeTripCustoms(_trip(to: 'cdg'), [
        makeLuggage(
          products: [
            _product(id: '1', name: 'Passport'),
            _product(id: '2', name: 'Face cream'),
            _product(id: '3', name: 'Butter'),
            _product(id: '4', name: 'Antiseptic wipes'),
          ],
        ),
      ]);

      List<String> about(String topic) => [
        for (final rec in result.recommendations)
          if (rec.topic == topic) ...rec.relatedItems,
      ];
      expect(about('biosecurity'), ['Butter']);
      expect(about('medicine'), ['Antiseptic wipes']);
      expect({for (final rec in result.recommendations) ...rec.relatedItems}, {'Butter', 'Antiseptic wipes'});
    });

    test('says when the trip has no arrival airport, and still gives general advice', () async {
      final result = await advisor().analyzeTripCustoms(_trip(from: 'CDG'), [packed]);

      expect(result.destinationLabel, 'Unknown destination');
      expect(result.summary, endsWith('Add an arrival airport to check its limits.'));
      expect(result.allowance, isNull);
      expect(result.recommendations.map((rec) => rec.title), contains('Review medicine restrictions'));
    });

    test("says when it can't tell which country the airport is in", () async {
      final result = await advisor().analyzeTripCustoms(_trip(to: 'ZZZ'), [packed]);

      expect(result.destinationLabel, 'ZZZ (ZZZ)');
      expect(result.summary, endsWith("Couldn't tell which country ZZZ is in, so its limits aren't checked."));
    });

    test('finds nothing to do for a trip with nothing to declare', () async {
      final result = await advisor().analyzeTripCustoms(_trip(from: 'CDG', to: 'NRT'), [
        makeLuggage(products: [_product(name: 'T-shirt')]),
      ]);
      expect(result.recommendations, isEmpty);
      expect(result.allowance!.status, 'within');
      expect(result.summary, 'Checked 1 item for arrival in Tokyo. Nothing needs declaring by what the items are called.');
    });
  });
}
