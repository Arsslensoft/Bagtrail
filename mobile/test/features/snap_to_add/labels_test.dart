import 'package:bagtrail/features/snap_to_add/labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('toSuggestions', () {
    test('offers the likely things, most likely first, but neither "nothing" nor a wild guess', () {
      expect(
        toSuggestions(const [Category('nothing', 0.4), Category('Sandals', 0.13), Category('Shoes', 0.41), Category('Socks', 0.02)]),
        const [Suggestion('Shoes', 0.41), Suggestion('Sandals', 0.13)],
      );
    });

    test('offers no name for a photo of nothing to pack', () {
      expect(toSuggestions(const [Category('nothing', 0.97), Category('Rug', 0.01)]), isEmpty);
    });

    test('keeps at most four', () {
      final many = [
        for (final (i, name) in ['Laptop', 'Phone', 'Backpack', 'Umbrella', 'Wallet'].indexed) Category(name, 0.5 - i / 10),
      ];
      expect(toSuggestions(many).map((s) => s.name), ['Laptop', 'Phone', 'Backpack', 'Umbrella']);
    });

    test('keeps equal scores in the order the model gave them', () {
      expect(toSuggestions(const [Category('Wallet', 0.2), Category('Purse', 0.2)]).map((s) => s.name), ['Wallet', 'Purse']);
    });
  });

  test('offers the common items, each once', () {
    expect(commonItems, hasLength(28));
    expect(commonItems.toSet(), hasLength(commonItems.length));
    expect(commonItems.first, 'Phone charger');
  });
}
