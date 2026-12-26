import 'package:bagtrail/features/packing/templates.dart';
import 'package:bagtrail/features/packing/types.dart';
import 'package:bagtrail/features/snap_to_add/labels.dart';
import 'package:bagtrail/utils/item_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('built-in templates', () {
    test('have unique ids, sections that exist and no item twice', () {
      expect({for (final t in builtInTemplates) t.id}, hasLength(builtInTemplates.length));
      for (final template in builtInTemplates) {
        final keys = [for (final item in template.items) nameKey(item.name)];
        expect(keys.toSet(), hasLength(keys.length), reason: template.name);
        for (final item in template.items) {
          expect(isPackingCategory(item.category.name), isTrue, reason: item.name);
          expect(item.quantity, greaterThanOrEqualTo(1), reason: item.name);
        }
      }
    });

    test('name shared items the way snap to add does, so they match', () {
      final common = {for (final name in commonItems) nameKey(name)};
      final essentials = builtInTemplates.firstWhere((t) => t.name == 'Essentials');
      for (final name in ['Phone charger', 'Travel adapter', 'Power bank', 'Socks', 'T-shirt', 'Toothbrush', 'Passport']) {
        expect(essentials.items.any((i) => i.name == name), isTrue, reason: name);
        expect(common.contains(nameKey(name)), isTrue, reason: name);
      }
    });
  });

  group('guessCategory', () {
    const cases = {
      'Phone charger': PackingCategory.electronics,
      'USB-C cables': PackingCategory.electronics,
      'Paracetamol tablets': PackingCategory.health,
      'Baby sun cream': PackingCategory.kids,
      'Nappies': PackingCategory.kids,
      'Passport': PackingCategory.documents,
      'Boarding passes': PackingCategory.documents,
      'Linen shirts': PackingCategory.clothing,
      'Cardigan': PackingCategory.clothing,
      'Travel pillow': PackingCategory.gear,
      'Nivea sun cream': PackingCategory.toiletries,
      'Sunglasses': PackingCategory.gear,
      'Jar of olives': PackingCategory.other,
    };
    for (final MapEntry(key: name, value: category) in cases.entries) {
      test('puts $name in ${category.name}', () {
        expect(guessCategory(name), category);
      });
    }
  });

  group('parseItemInput', () {
    const cases = {
      '3 T-shirts': (name: 'T-shirts', quantity: 3),
      '2 x socks': (name: 'socks', quantity: 2),
      'Socks x4': (name: 'Socks', quantity: 4),
      'Socks ×2': (name: 'Socks', quantity: 2),
      '  Rain   jacket ': (name: 'Rain jacket', quantity: 1),
      '3D glasses': (name: '3D glasses', quantity: 1),
      '100 ml bottle': (name: '100 ml bottle', quantity: 1),
      '0 hats': (name: 'hats', quantity: 1),
    };
    for (final MapEntry(key: text, value: expected) in cases.entries) {
      test('reads "$text"', () {
        expect(parseItemInput(text), expected);
      });
    }

    test('reads nothing from blank input', () {
      expect(parseItemInput('   '), isNull);
    });
  });
}
