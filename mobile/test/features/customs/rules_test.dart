import 'dart:io';

import 'package:bagtrail/features/customs/rules.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rule_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every rule file is valid and shipped', () async {
    final files = [
      for (final file in Directory('assets/customs').listSync())
        if (file.path.endsWith('.json')) file.uri.pathSegments.last.replaceAll('.json', ''),
    ]..sort();
    expect(files, ruleFileIds);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final set = await container.read(customsRulesProvider.future);
    expect(set.regions, hasLength(ruleFileIds.length));
    expect(set.forCountry('fr')!.id, 'eu');
    expect(set.forCountry('XX'), isNull);
  });

  // Limits change: this keeps a release from shipping rules nobody has
  // looked at in half a year. Check the file against its sources, then
  // move its `verifiedAt`, as docs/customs-rules.md says.
  test('every rule file was checked against its sources in the last 180 days', () {
    final oldest = DateTime.now().subtract(const Duration(days: 180));
    for (final id in ruleFileIds) {
      final region = Region.parse(File('assets/customs/$id.json').readAsStringSync());
      expect(DateTime.parse(region.verifiedAt).isAfter(oldest), isTrue, reason: '$id was last checked on ${region.verifiedAt}');
    }
  });

  test('a country without its own agency gets the default one', () {
    final region = Region.parse(testland);
    expect((region.agency('TM').name, region.agency('TL').name), ('TM Customs', 'Testland Customs'));
  });

  test('a broken rule file is refused', () {
    String swap(String from, String to) {
      expect(testland, contains(from));
      return testland.replaceFirst(from, to);
    }

    const rule = '{"topic": "medicine", "text": "Carry a prescription.", "source": "allow"';
    String when(String trigger, [String rest = ', "title": "T", "severity": "high"']) => swap(rule, '$rule$rest, "when": $trigger');
    expect(() => Region.parse(when('{"traits": ["medicine"]}')), returnsNormally);

    for (final MapEntry(key: what, value: text) in {
      'unknown source': swap('"source": "allow", "quote": "800"', '"source": "nope", "quote": "800"'),
      'two limits': swap('"litres": 4}', '"litres": 4, "count": 2}'),
      'unknown type': swap('"types": ["beer"]', '"types": ["lager"]'),
      'misspelt field': swap('"minAge": 17, "groups"', '"minimumAge": 17, "groups"'),
      'http source': swap('https://customs.example/allowances', 'http://customs.example/allowances'),
      'lower-case country': swap('"countries": ["TL", "TM"]', '"countries": ["tl", "TM"]'),
      'traveller misspelt': swap('"traveller": "resident"', '"traveller": "residents"'),
      'matches nothing': swap('{"types": ["cigars"], "count": 50}', '{"count": 50}'),
      'duplicate source id': swap(
        '"sources": [{"id": "allow"',
        '"sources": [{"id": "allow", "title": "x", "url": "https://x.example"}, {"id": "allow"',
      ),
      'unknown trait': when('{"traits": ["medecine"]}'),
      'unknown section': when('{"over": ["booze"]}'),
      'empty trigger': when('{"from": ["TL"]}'),
      'trigger without a title': when('{"traits": ["medicine"]}', ''),
    }.entries) {
      expect(() => Region.parse(text), throwsFormatException, reason: what);
    }
    expect(
      () => RuleSet([Region.parse(testland), Region.parse(zeroland.replaceFirst('["ZL"]', '["TL"]'))]),
      throwsFormatException,
      reason: 'a country in two regions',
    );
  });
}
