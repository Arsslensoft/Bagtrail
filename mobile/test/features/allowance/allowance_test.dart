import 'package:bagtrail/features/allowance/airlines.dart';
import 'package:bagtrail/features/allowance/allowance.dart';
import 'package:bagtrail/features/allowance/rules.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

Trip _trip({String? flightNumber}) => makeTrip(change: (t) => t.copyWith(flightNumber: flightNumber));

Luggage _bag({LuggageKind? kind, String? boardingPass, String? baggageTag, double? allowanceKg, List<Product> products = const []}) =>
    makeLuggage(
      products: products,
      change: (l) => l.copyWith(kind: kind, boardingPass: boardingPass, baggageTag: baggageTag, allowanceKg: allowanceKg),
    );

void main() {
  group('airlineFromFlightNumber', () {
    for (final (flight, code) in [('BA 234', 'BA'), ('lh714', 'LH'), ('U21234', 'U2'), ('  W6 2301', 'W6')]) {
      test('"$flight" → $code', () => expect(airlineFromFlightNumber(flight), code));
    }

    for (final flight in [null, '', 'TBC', 'B']) {
      test('finds none in "$flight"', () => expect(airlineFromFlightNumber(flight), isNull));
    }
  });

  group('resolveAllowance', () {
    test('has no limit until the bag is known to be checked or cabin', () {
      final allowance = resolveAllowance(_bag(), _trip(flightNumber: 'LH714'));
      expect([allowance.airlineCode, allowance.airlineName, allowance.source], ['LH', 'Lufthansa', AllowanceSource.airline]);
      expect(allowance.limitKg, isNull);
      expect(allowance.noWeightLimit, isFalse);
    });

    test('reads the airline and cabin from the boarding pass first', () {
      final luggage = _bag(
        kind: LuggageKind.checked,
        boardingPass: buildBoardingPass(carrier: 'AF', compartment: 'J'),
      );
      final allowance = resolveAllowance(luggage, _trip(flightNumber: 'LH714'));
      expect(
        [allowance.airlineCode, allowance.cabinClass, allowance.limitKg, allowance.source],
        ['AF', CabinClass.business, 32, AllowanceSource.airline],
      );
    });

    test('falls back from first class to the nearest class the airline lists', () {
      final luggage = _bag(
        kind: LuggageKind.checked,
        boardingPass: buildBoardingPass(carrier: 'CX', compartment: 'F'),
      );
      expect(resolveAllowance(luggage).limitKg, 32);
    });

    test('uses the cabin bag limit, which some airlines do not set', () {
      expect(resolveAllowance(_bag(kind: LuggageKind.cabin), _trip(flightNumber: 'AF1234')).limitKg, 12);
      final none = resolveAllowance(_bag(kind: LuggageKind.cabin), _trip(flightNumber: 'AA100'));
      expect(none.limitKg, isNull);
      expect(none.noWeightLimit, isTrue);
    });

    test('finds the airline from the bag tag when nothing else names it', () {
      final allowance = resolveAllowance(_bag(kind: LuggageKind.checked, baggageTag: '0017123456'));
      expect([allowance.airlineCode, allowance.limitKg], ['LH', 23]);
    });

    test('uses the most common limits for an airline it has no data for', () {
      final allowance = resolveAllowance(_bag(kind: LuggageKind.cabin), _trip(flightNumber: 'TU 712'));
      expect([allowance.airlineCode, allowance.source, allowance.limitKg], ['TU', AllowanceSource.typical, 8]);
    });

    test('prefers the limit the traveller entered from their ticket', () {
      final allowance = resolveAllowance(_bag(kind: LuggageKind.checked, allowanceKg: 30), _trip(flightNumber: 'EK1'));
      expect([allowance.limitKg, allowance.source], [30, AllowanceSource.yours]);
    });
  });

  group('checkBagRules', () {
    /// A bag holding one item per entry: a name, or a product to adjust.
    Luggage bag(LuggageKind? kind, List<Object> items) => _bag(
      kind: kind,
      products: [
        for (final (i, item) in items.indexed)
          item is String ? makeProduct(id: 'p$i', name: item) : (item as Product Function(String id))('p$i'),
      ],
    );

    Product Function(String id) item(String name, {String? netContent, double? volumeMl, int quantity = 1}) =>
        (id) => makeProduct(
          id: id,
          name: name,
          quantity: quantity,
          change: (p) => p.copyWith(netContent: netContent, volumeMl: volumeMl),
        );

    List<Object> summary(List<RuleFinding> findings) => [
      for (final f in findings) [f.id.id, f.level.name, f.productIds],
    ];

    test('checks nothing until the bag is known to be checked or cabin', () {
      expect(checkBagRules(bag(null, ['Power bank', 'Pocket knife'])), isEmpty);
    });

    test('stops large liquids at security and asks about the ones of unknown size', () {
      final findings = checkBagRules(
        bag(LuggageKind.cabin, [item('Shampoo', netContent: '250 ml'), item('Toothpaste', volumeMl: 75), 'Sunscreen', 'T-shirt']),
      );
      expect(summary(findings), [
        [
          'liquid-too-big',
          'error',
          ['p0'],
        ],
        [
          'liquid-unknown-size',
          'warning',
          ['p2'],
        ],
        [
          'liquids-bag',
          'info',
          ['p0', 'p1', 'p2'],
        ],
      ]);
    });

    test('lets a travel-size bottle sold by the fluid ounce through', () {
      final findings = checkBagRules(
        bag(LuggageKind.cabin, [item('Shampoo', netContent: '3.4 fl oz'), item('Lotion', netContent: '3.5 fl oz')]),
      );
      expect(summary(findings).first, [
        'liquid-too-big',
        'error',
        ['p1'],
      ]);
    });

    test('warns when the liquids will not fit one 1-litre bag', () {
      final findings = checkBagRules(bag(LuggageKind.cabin, [item('Travel shampoo', volumeMl: 100, quantity: 11)]));
      final liquidsBag = findings.firstWhere((f) => f.id == RuleFindingId.liquidsBag);
      expect([liquidsBag.level, liquidsBag.title], [RuleLevel.warning, 'About 1100 ml of liquids: more than one 1-litre bag']);
    });

    test('keeps blades and tools out of the cabin, and asks about scissors', () {
      final findings = checkBagRules(bag(LuggageKind.cabin, ['Swiss army knife', 'Screwdriver set', 'Nail scissors', 'Power bank']));
      expect(
        [
          for (final f in findings) [f.id.id, f.productIds],
        ],
        [
          [
            'sharp-cabin',
            ['p0', 'p1'],
          ],
          [
            'scissors-cabin',
            ['p2'],
          ],
        ],
      );
    });

    test('keeps spare batteries and lighters out of the hold, and advises carrying devices', () {
      final findings = checkBagRules(
        bag(LuggageKind.checked, ['Anker power bank', 'Laptop', 'Laptop charger', 'Phone case', 'Lighter', 'Shampoo']),
      );
      expect(summary(findings), [
        [
          'battery-checked',
          'error',
          ['p0'],
        ],
        [
          'device-checked',
          'warning',
          ['p1'],
        ],
        [
          'lighter-checked',
          'error',
          ['p4'],
        ],
      ]);
    });

    test('turns findings into chips for the items they concern', () {
      final tags = ruleTagsByProduct(checkBagRules(bag(LuggageKind.cabin, [item('Shampoo', netContent: '250 ml'), 'Knife'])));
      expect(tags['p0']?.map((t) => t.label), ['Over 100 ml']);
      expect(tags['p1']?.map((t) => t.label), ['Not in the cabin']);
    });
  });
}
