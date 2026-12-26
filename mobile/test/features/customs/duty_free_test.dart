import 'dart:io';

import 'package:bagtrail/features/customs/duty_free.dart';
import 'package:bagtrail/features/customs/rules.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rule_fixtures.dart';

final _set = RuleSet([
  for (final text in [testland, zeroland, exland, pickland, totalland]) Region.parse(text),
]);
final _real = RuleSet([for (final id in ruleFileIds) Region.parse(File('assets/customs/$id.json').readAsStringSync())]);

const _visitor = AllowanceTrip(origin: 'US', destination: 'TL', traveller: 'visitor');

AllowanceItem _bottle(String ref, String kind, double abv, double litres, [int n = 1]) =>
    AllowanceItem(ref: ref, kind: kind, abv: abv, litresPerUnit: litres, quantity: n);
AllowanceItem _count(String ref, String kind, double count, [int n = 1]) =>
    AllowanceItem(ref: ref, kind: kind, countPerUnit: count, quantity: n);
AllowanceItem _bought(String ref, double value, String currency, {int n = 1}) =>
    AllowanceItem(ref: ref, value: value, currency: currency, boughtOnTrip: true, quantity: n);

AllowanceCheck _check(AllowanceTrip trip, [List<AllowanceItem> items = const [], Convert? convert]) =>
    checkAllowance(_set.forCountry(trip.destination), trip, items, convert: convert);
AllowanceCheck _checkReal(AllowanceTrip trip, [List<AllowanceItem> items = const []]) {
  final region = _real.forCountry(trip.destination);
  expect(region, isNotNull, reason: 'no rules for ${trip.destination}');
  return checkAllowance(region, trip, items);
}

AllowanceGroup _group(AllowanceCheck check, String label) => check.groups!.firstWhere((g) => g.label == label);

void main() {
  group('the allowance check', () {
    test('finds spirits over the limit, and lists only groups with items', () {
      final check = _check(_visitor, [_bottle('i1', 'spirits', 40, 0.7, 2)]);
      expect(check.status, 'over');
      final g = _group(check, 'Spirits or other alcohol');
      expect((g.status, g.used), ('over', 1.4));
      expect((g.lines.single.amount, g.lines.single.limit, g.lines.single.unit), (1.4, 1, 'L'));
      expect(check.groups, hasLength(1));
    });

    test('lets alternatives share one allowance', () {
      final check = _check(_visitor, [
        _bottle('whisky', 'spirits', 40, 0.5),
        _bottle('port', 'fortified_wine', 20, 1),
        _bottle('bordeaux', 'wine', 13, 0.75, 6),
      ]);
      final shared = _group(check, 'Spirits or other alcohol');
      expect((shared.status, shared.used), ('within', 1));
      final wine = _group(check, 'Still wine');
      expect((wine.status, wine.lines.single.amount), ('over', 4.5));
      expect(check.status, 'over');
    });

    test('goes by strength: a 20% liqueur is not "over 22%"', () {
      final g = _group(_check(_visitor, [_bottle('liqueur', 'spirits', 20, 0.7)]), 'Spirits or other alcohol');
      expect((g.lines.single.label, g.used), ('alcohol up to 22%', 0.35));
    });

    test('counts each kind of tobacco in its own unit', () {
      final g = _group(
        _check(_visitor, [
          _count('carton', 'cigarettes', 200),
          const AllowanceItem(ref: 'pouch', kind: 'smoking_tobacco', gramsPerUnit: 50),
        ]),
        'Tobacco',
      );
      expect((g.status, g.used), ('over', 1.2));
    });

    test('takes any amount as over where nothing is duty-free', () {
      final g = _group(_check(const AllowanceTrip(origin: 'TL', destination: 'ZL'), [_count('pack', 'cigarettes', 20)]), 'Cigarettes');
      expect((g.status, g.used), ('over', null));
    });

    test('reports items without a size rather than guessing', () {
      final g = _group(_check(_visitor, [_bottle('mystery', 'spirits', 40, 0)]), 'Spirits or other alcohol');
      expect(
        [g.unmeasured, g.used],
        [
          ['mystery'],
          0,
        ],
      );
    });

    test('lists what no allowance covers', () {
      expect(_check(_visitor, [const AllowanceItem(ref: 'vape', kind: 'e_liquid', millilitresPerUnit: 10)]).uncovered, ['vape']);
    });

    test('adds up only goods bought on the trip, and not alcohol', () {
      final goods = _check(_visitor, [
        _bought('watch', 400, 'USD'),
        _bought('shoes', 50, 'EUR', n: 2),
        const AllowanceItem(ref: 'laptop', value: 1500, currency: 'EUR'),
        const AllowanceItem(ref: 'whisky', kind: 'spirits', abv: 40, litresPerUnit: 0.7, value: 300, currency: 'EUR', boughtOnTrip: true),
      ], (amount, from, to) => from == 'USD' && to == 'EUR' ? amount * 0.9 : null).goods!;
      expect((goods.status, goods.total, goods.limit), ('over', 460, 430));
      expect(goods.counted, ['watch', 'shoes']);
    });

    test('says when a price or a rate is missing', () {
      final goods = _check(_visitor, [_bought('bag', 0, ''), _bought('rug', 900, 'TND'), _bought('tea', 10, 'EUR')]).goods!;
      expect((goods.status, goods.total), ('incomplete', 10));
      expect(goods.unpriced, ['bag']);
      expect(goods.unconverted, ['rug']);
    });

    test('is within when nothing was bought on the trip', () {
      final check = _check(_visitor, [const AllowanceItem(ref: 'shirt', quantity: 3)]);
      expect((check.goods!.status, check.status), ('nothing_counted', 'within'));
    });

    test('picks the variant by traveller and time away, and says what it assumed', () {
      final gin = [_bottle('gin', 'spirits', 40, 0.7, 2)];
      AllowanceCheck home(int? hours) =>
          _check(AllowanceTrip(origin: 'US', destination: 'TL', traveller: 'resident', hoursAway: hours), gin);
      expect((home(72).goods!.limit, home(72).status), (800, 'within'));
      expect(home(24).goods!.limit, 430);
      expect(home(null).goods!.limit, 800);
      expect(home(null).assumptions, contains('You were away at least 2 days.'));
    });

    test('knows domestic trips, free movement and countries without rules', () {
      expect(_check(const AllowanceTrip(origin: 'TL', destination: 'TL')).status, 'domestic');
      expect(_check(const AllowanceTrip(origin: 'TM', destination: 'TL')).status, 'exempt');
      expect(_check(const AllowanceTrip(origin: 'TL', destination: 'XX')).status, 'unsupported');
    });

    test('uses the one alternative that fits best where the traveller picks one', () {
      const trip = AllowanceTrip(origin: 'TL', destination: 'EX');
      final whisky = _bottle('whisky', 'spirits', 40, 0.75);
      for (final (items, status, used, line) in [
        ([_bottle('w', 'wine', 13, 1.2)], 'within', 0.8, 'wine'),
        ([_bottle('beer', 'beer', 5, 6)], 'within', 0.706, 'beer'),
        ([_bottle('w', 'wine', 13, 0.75), whisky], 'over', 1.316, 'any alcohol'),
        ([_bottle('w', 'wine', 13, 0.5), _bottle('mini', 'spirits', 40, 0.5)], 'within', 0.877, 'any alcohol'),
      ]) {
        final g = _group(_check(trip, items), 'Alcohol');
        expect((g.status, g.used, g.lines.single.label, g.exclusive), (status, used, line, true));
      }
      final mixed = _group(
        _check(const AllowanceTrip(origin: 'TL', destination: 'PK'), [_bottle('w', 'wine', 13, 0.75), _bottle('b', 'beer', 0, 0.5)]),
        'Alcohol',
      );
      expect((mixed.status, mixed.mixed, mixed.used), ('over', true, null));
    });

    test('caps the whole section with a total', () {
      final check = _check(const AllowanceTrip(origin: 'FR', destination: 'TT'), [
        _bottle('gin', 'spirits', 40, 1),
        _bottle('wine', 'wine', 13, 0.75, 2),
      ]);
      expect((_group(check, 'Spirits').status, _group(check, 'Wine and beer').status), ('within', 'within'));
      final total = _group(check, 'All liquor together');
      expect((total.status, total.used, check.status), ('over', 1.25, 'over'));
      final neighbour = _check(const AllowanceTrip(origin: 'NB', destination: 'TT'), [_bottle('gin', 'spirits', 0, 0.7)]);
      expect(_group(neighbour, 'No liquor').status, 'over');
      expect(_check(const AllowanceTrip(destination: 'TT')).assumptions, contains('You are not arriving from NB.'));
    });
  });

  // A few well-known official limits, so an edit to a rule file that breaks
  // one fails here rather than in a traveller's customs queue.
  group('the shipped limits', () {
    AllowanceTrip visit(String to, {String from = 'FR', int? hours}) =>
        AllowanceTrip(origin: from, destination: to, traveller: 'visitor', hoursAway: hours);
    AllowanceTrip home(String to, {String from = 'FR', int? hours}) =>
        AllowanceTrip(origin: from, destination: to, traveller: 'resident', hoursAway: hours);
    final whisky = _bottle('whisky', 'spirits', 40, 0.7);
    AllowanceItem wine(int n, [double litres = 0.75]) => _bottle('wine', 'wine', 13, litres, n);
    final carton = _count('carton', 'cigarettes', 200);
    (double, String) goods(AllowanceTrip trip) => switch (_checkReal(trip).goods!) {
      final g => (g.limit, g.currency),
    };

    test('EU', () {
      final trip = visit('FR', from: 'US');
      expect(_checkReal(trip, [_bottle('whisky', 'spirits', 40, 0.7, 2)]).status, 'over');
      expect(_checkReal(trip, [whisky, _bottle('cider', 'cider', 5, 0.5)]).status, 'within');
      expect(_checkReal(trip, [wine(6)]).status, 'over');
      expect(_checkReal(trip, [carton]).status, 'within');
      expect(_checkReal(const AllowanceTrip(origin: 'DE', destination: 'FR'), [wine(30)]).status, 'exempt');
      expect(goods(trip), (430, 'EUR'));
      final eu = _real.forCountry('FR')!;
      expect(eu.agency('fr').name, isNot(eu.agencies['*']!.name));
    });

    test('UK: cider shares the beer allowance', () {
      final check = _checkReal(visit('GB'), [_bottle('lager', 'beer', 5, 0.5, 40), _bottle('cider', 'cider', 5, 0.5, 20)]);
      expect(check.status, 'within');
      expect(check.groups!.single.lines.single.items, ['lager', 'cider']);
      expect(goods(visit('GB')), (390, 'GBP'));
    });

    test('Switzerland counts alcohol in the CHF 150', () {
      final trip = visit('CH', from: 'TN');
      expect(_checkReal(trip, [wine(6), whisky]).status, 'within');
      final found = _checkReal(trip, [
        _bought('watch', 100, 'CHF'),
        const AllowanceItem(ref: 'whisky', kind: 'spirits', abv: 40, litresPerUnit: 0.7, value: 60, currency: 'CHF', boughtOnTrip: true),
      ]).goods!;
      expect((found.status, found.total), ('over', 160));
    });

    test('Canada', () {
      final week = home('CA', hours: 7 * 24);
      expect(_checkReal(week, [wine(2)]).status, 'within');
      expect(_checkReal(week, [wine(2), _bottle('whisky', 'spirits', 40, 0.75)]).status, 'over');
      expect(_checkReal(week, [_bought('tv', 900, 'CAD')]).status, 'over');
      expect(goods(week), (800, 'CAD'));
      final dayTrip = home('CA', from: 'US', hours: 30);
      expect(_checkReal(dayTrip, [wine(1)]).status, 'over');
      expect(goods(dayTrip), (200, 'CAD'));
    });

    test('United States', () {
      final week = home('US', hours: 7 * 24);
      expect(_checkReal(week, [wine(2)]).status, 'over');
      expect(goods(week), (800, 'USD'));
      final dayTrip = _checkReal(home('US', hours: 30));
      expect(dayTrip.goods!.limit, 200);
      expect(dayTrip.assumptions!.join(' '), isNot(contains('away')));
      // The USD 100 for visitors is for gifts, so the rules give no value limit.
      expect(_checkReal(visit('US')).goods, isNull);
      expect(_checkReal(const AllowanceTrip(origin: 'PR', destination: 'US')).status, 'exempt');
    });

    test('Asia and the Pacific', () {
      expect(_checkReal(visit('AU'), [wine(3)]).status, 'within');
      expect(_checkReal(visit('AU'), [wine(4)]).status, 'over');
      expect(_checkReal(visit('AU'), [carton]).status, 'over');
      expect(goods(visit('AU')), (900, 'AUD'));
      expect(_checkReal(visit('NZ'), [wine(6), _bottle('whisky', 'spirits', 40, 1, 3)]).status, 'within');
      expect(_checkReal(visit('JP'), [_bottle('sake', 'other_alcohol', 15, 0.72, 3)]).status, 'within');
      expect(_checkReal(visit('JP'), [wine(4)]).status, 'over');
      expect(goods(visit('JP')), (200000, 'JPY'));

      final week = visit('SG', hours: 7 * 24);
      expect(_checkReal(week, [_bottle('gin', 'spirits', 40, 1), wine(1, 1)]).status, 'within');
      expect(_checkReal(week, [_bottle('gin', 'spirits', 40, 1), wine(2)]).status, 'over');
      expect(_checkReal(week, [_count('pack', 'cigarettes', 20)]).status, 'over');
      final fromKL = visit('SG', from: 'MY', hours: 7 * 24);
      expect(_checkReal(fromKL, [wine(1)]).status, 'over');
      expect(goods(fromKL).$1, 500);
      expect(goods(visit('SG', hours: 24)).$1, 100);
    });

    test('the Middle East and North Africa', () {
      expect(_checkReal(visit('AE'), [_bottle('beer', 'beer', 5, 0.355, 48)]).status, 'within');
      expect(_checkReal(visit('AE'), [_bottle('beer', 'beer', 5, 0.355, 24), wine(2)]).status, 'over');
      expect(goods(visit('AE')), (3000, 'AED'));
      expect(_checkReal(visit('TR'), [_bottle('raki', 'spirits', 45, 1), wine(2)]).status, 'within');
      expect(goods(visit('TR')), (430, 'EUR'));
      expect(_checkReal(visit('DZ'), [wine(2)]).status, 'within');
      expect(_checkReal(visit('DZ'), [wine(1), whisky]).status, 'over');
      expect(_checkReal(home('TN'), [whisky]).status, 'within');
      expect(_checkReal(home('TN'), [_count('cartons', 'cigarettes', 200, 2)]).status, 'over');
      expect(_checkReal(home('TN')).goods, isNull);
      expect(_checkReal(visit('MA'), [const AllowanceItem(ref: 'p', kind: 'smoking_tobacco', gramsPerUnit: 250)]).status, 'over');
      expect(_checkReal(visit('EG'), [wine(2)]).status, 'over');
      expect(goods(visit('EG')).$1, 15000);
    });
  });
}
