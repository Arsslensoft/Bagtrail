import 'dart:io';

import 'package:bagtrail/features/customs/advisor.dart';
import 'package:bagtrail/features/customs/duty_free.dart';
import 'package:bagtrail/features/customs/full_check.dart';
import 'package:bagtrail/features/customs/item_reader.dart';
import 'package:bagtrail/features/customs/rates.dart';
import 'package:bagtrail/features/customs/rules.dart';
import 'package:bagtrail/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

final _rules = RuleSet([for (final id in ruleFileIds) Region.parse(File('assets/customs/$id.json').readAsStringSync())]);
final _rates = Rates.parse(File('assets/rates.json').readAsStringSync());

Product _item(String name, {int n = 1, String? description, double? value, String? currency}) => Product(
  id: name,
  barcode: itemCode(name),
  name: name,
  description: description,
  quantity: n,
  addedAt: '2026-01-01T00:00:00.000Z',
  value: value,
  currency: currency,
  boughtOnTrip: value == null ? null : true,
);

FullCheck _check(String from, String to, String traveller, List<Product> products) => checkCustoms(
  region: _rules.forCountry(to),
  trip: AllowanceTrip(origin: from, destination: to, traveller: traveller),
  place: to,
  products: products,
  reader: const ItemReader(),
  rates: _rates,
);

/// The advice about [name], the most severe first.
List<CustomsRecommendation> _about(FullCheck check, String name) => [
  for (final rec in check.recommendations)
    if (rec.relatedItems.contains(name)) rec,
];

/// Expects advice of [severity] about [name] that says one of [words], from an official page.
void _expectAdvice(FullCheck check, String name, CustomsSeverity severity, String words) {
  final said = _about(check, name).where(
    (rec) =>
        rec.severity.index <= severity.index &&
        RegExp(words, caseSensitive: false).hasMatch('${rec.title} ${rec.action}') &&
        (rec.sources?.isNotEmpty ?? false),
  );
  expect(said, isNotEmpty, reason: 'nothing ${severity.name} about "$name" says $words: ${[for (final r in _about(check, name)) r.title]}');
  final cited = {for (final source in check.sources) source.id};
  expect(cited, containsAll(said.first.sources!));
}

void main() {
  test('Japan: stimulant and controlled medicines, whisky', () {
    final check = _check('FR', 'JP', 'visitor', [
      _item('Adderall XR 20mg capsules'),
      _item('Sudafed Decongestant', description: 'pseudoephedrine tablets'),
      _item('Johnnie Walker Black Label 70cl', n: 2),
      _item('Ibuprofen 400mg'),
      _item('T-shirts', n: 5),
    ]);
    _expectAdvice(check, 'Adderall XR 20mg capsules', CustomsSeverity.high, 'prohibit|banned|not allowed|cannot|illegal');
    _expectAdvice(check, 'Sudafed Decongestant', CustomsSeverity.medium, 'permission|permit|approval|certificate|confirmation');
    _expectAdvice(check, 'Ibuprofen 400mg', CustomsSeverity.medium, 'medicine');
    expect(_about(check, 'T-shirts'), isEmpty);
    expect(check.allowance.status, 'within');
  });

  test('Australia: food, honey and nicotine pouches', () {
    final check = _check('SG', 'AU', 'visitor', [
      _item('Manuka honey 500g'),
      _item('Beef jerky', n: 2),
      _item('ZYN nicotine pouches', n: 3),
      _item('Penfolds Shiraz 750ml', n: 2),
    ]);
    _expectAdvice(check, 'Manuka honey 500g', CustomsSeverity.high, 'declare');
    _expectAdvice(check, 'Beef jerky', CustomsSeverity.high, 'declare');
    _expectAdvice(check, 'ZYN nicotine pouches', CustomsSeverity.high, 'prohibit|banned|cannot|not allowed');
    expect(check.allowance.status, 'within');
  });

  test('Singapore: gum, vape and cigarettes', () {
    final check = _check('GB', 'SG', 'visitor', [
      _item("Wrigley's Extra chewing gum", n: 4),
      _item('Elf Bar 600 disposable vape', n: 3),
      _item('Marlboro Gold carton'),
    ]);
    _expectAdvice(check, "Wrigley's Extra chewing gum", CustomsSeverity.high, 'prohibit|banned|cannot|not allowed');
    _expectAdvice(check, 'Elf Bar 600 disposable vape', CustomsSeverity.high, 'prohibit|banned|cannot|not allowed|illegal');
    _expectAdvice(check, 'Marlboro Gold carton', CustomsSeverity.medium, 'declare|duty|tax');
    expect(check.allowance.status, 'over');
  });

  test('United States: Cuban cigars and salami, returning home', () {
    final check = _check('ES', 'US', 'resident', [
      _item('Cohiba Siglo VI cigars', description: 'Habanos, Cuba'),
      _item('Iberico salami'),
      _item('Manchego cheese'),
      _item('Leather jacket', value: 950, currency: 'EUR'),
    ]);
    _expectAdvice(check, 'Cohiba Siglo VI cigars', CustomsSeverity.high, 'cuba');
    _expectAdvice(check, 'Iberico salami', CustomsSeverity.medium, 'declare');
    // EUR 950 is over USD 800, and no rule speaks of it, so the check says it itself.
    expect(check.allowance.goods!.status, 'over');
    expect(_about(check, 'Leather jacket').single.title, 'Declare what is over the duty-free allowance');
    expect(check.allowance.assumptions!.last, 'Other currencies are converted at the rates of ${_rates.date}.');
  });

  test('France from Tunisia: merguez, boukha and dates', () {
    final check = _check('TN', 'FR', 'resident', [
      _item('Merguez sausages'),
      _item('Boukha Bokobsa 70cl', n: 2),
      _item('Deglet Nour dates 1kg'),
      _item('Harissa tube', n: 2),
    ]);
    _expectAdvice(check, 'Merguez sausages', CustomsSeverity.high, 'meat|not allowed|prohibit|banned|cannot');
    expect(check.allowance.status, 'over');
  });

  test('Canada: cannabis gummies', () {
    final check = _check('NL', 'CA', 'resident', [_item('CBD gummies 10mg'), _item('Stroopwafels', n: 2)]);
    _expectAdvice(check, 'CBD gummies 10mg', CustomsSeverity.high, 'cannabis|cbd|illegal|offence|prohibit');
    expect(_about(check, 'Stroopwafels'), isEmpty);
  });

  test('inside the EU only medicines and batteries get advice', () {
    final check = _check('DE', 'FR', 'visitor', [
      _item('Salami'),
      _item('Diazepam 5mg'),
      _item('Red wine 75cl', n: 30),
      _item('Power bank'),
    ]);
    expect(check.allowance.status, 'exempt');
    expect(_about(check, 'Salami'), isEmpty);
    expect(_about(check, 'Red wine 75cl'), isEmpty);
    expect(_about(check, 'Diazepam 5mg').single.topic, 'medicine');
    expect(_about(check, 'Power bank').single.topic, 'electronics');
  });

  test('a rule about other arrivals is left out', () {
    // The UK bans meat from the EU and from elsewhere under different rules.
    List<String> titles(String from) => [
      for (final rec in _about(_check(from, 'GB', 'visitor', [_item('Salami')]), 'Salami')) rec.title,
    ];
    expect(titles('FR'), ['Meat and dairy from the EU are banned for now']);
    expect(titles('TN'), ['Meat and milk products cannot come from outside Europe']);
  });

  test('a domestic flight has no check', () {
    final check = _check('FR', 'FR', 'visitor', [_item('Salami')]);
    expect(check.recommendations, isEmpty);
    expect(check.allowance.status, 'domestic');
  });

  test('a country without rules gets general advice, and says to check its own site', () {
    final check = _check('FR', 'BR', 'visitor', [_item('Salami'), _item('Ibuprofen'), _item('Rolex Submariner')]);
    expect(check.allowance.status, 'unsupported');
    expect([for (final rec in check.recommendations) rec.topic], ['medicine', 'biosecurity', 'valuables']);
    expect(check.sources, isEmpty);
    expect(check.notice, contains("destination's official customs website"));
  });

  test('items it cannot read are named, not passed over', () {
    final check = _check('FR', 'JP', 'visitor', [_item('Unknown item')]);
    expect(check.recommendations.single.title, 'Check 1 item yourself');
  });

  test('advice comes most severe first', () {
    final check = _check('GB', 'US', 'resident', [
      _item('Diazepam'),
      _item('Cheddar cheese'),
      _item('Cash'),
      _item('Marlboro carton', n: 3),
    ]);
    final order = [for (final rec in check.recommendations) rec.severity.index];
    expect(order, [...order]..sort());
  });
}
