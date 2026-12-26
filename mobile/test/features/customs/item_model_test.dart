import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/features/customs/item_model.dart';
import 'package:bagtrail/features/customs/keywords.dart';
import 'package:bagtrail/features/customs/traits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final file = File(itemModelAsset).readAsBytesSync();
  final model = ItemModel(file);

  /// What the trainer computed for each text, from the file it wrote.
  final golden = [
    for (final entry in jsonDecode(File('test/fixtures/customs/items_golden.json').readAsStringSync()) as List)
      (
        text: (entry as Map)['text'] as String,
        words: [for (final word in entry['words'] as List) (word as List).cast<int>()],
        scores: [for (final score in entry['scores'] as List) (score as num).toDouble()],
      ),
  ];

  test('reads a text the way the trainer does', () {
    expect(golden.length, greaterThan(20));
    for (final (:text, :words, scores: _) in golden) {
      expect(
        itemWords(text, size: model.size, most: model.words),
        words,
        reason: text,
      );
    }
  });

  test('gives the scores the trainer computed', () {
    for (final (:text, words: _, :scores) in golden) {
      final ours = model.scores(text);
      for (final (i, score) in scores.indexed) {
        expect(ours[i], closeTo(score, 2e-3), reason: '$text: ${model.names[i]}');
      }
    }
  });

  test('scores every trait the app knows, and no other', () {
    expect(model.names, [for (final trait in ItemTrait.values) trait.json]);
  });

  // None of these names is among those the model is measured with, in ml/.
  test('knows names the keywords have never heard of', () {
    for (final (name, trait) in [
      ('Rosuvastatin', ItemTrait.medicine),
      ('Flurazepam', ItemTrait.medPsychotropic),
      ('Mettwurst', ItemTrait.meat),
      ('Taleggio', ItemTrait.dairy),
      ('Ardbeg', ItemTrait.spirits),
      ('Beretta 92', ItemTrait.weapon),
    ]) {
      final text = foldText(name);
      expect(keywordTraits(text), isNot(contains(trait)), reason: name);
      expect(model.traits(text), contains(trait), reason: name);
    }
  });

  test('finds nothing in ordinary things', () {
    for (final name in ['Cardigan', 'Hairbrush', 'Notebook', 'Wine rack', 'Lemon shampoo', 'Pillowcase', 'Suitcase']) {
      expect(model.traits(foldText(name)), isEmpty, reason: name);
    }
  });

  test('reads what the words mean together', () {
    for (final (name, trait, other) in [
      ('Coffee', ItemTrait.food, 'Coffee grinder'),
      ('Red wine', ItemTrait.wine, 'Wine glasses'),
      ('Oranges', ItemTrait.fruitVeg, 'Orange scarf'),
      ('Honey', ItemTrait.honey, 'Honey soap'),
    ]) {
      expect(model.traits(foldText(name)), contains(trait), reason: name);
      expect(model.traits(foldText(other)), isNot(contains(trait)), reason: other);
      expect(model.ruledOut(foldText(name)), isNot(contains(trait)), reason: name);
    }
  });

  test('is never sure that a device has no battery in it', () {
    for (final name in ['Laptop', 'MacBook Pro', 'iPad', 'AirPods', 'Smartwatch', 'Bluetooth earphones', 'Electric shaver']) {
      expect(model.ruledOut(foldText(name)), isNot(contains(ItemTrait.battery)), reason: name);
    }
  });

  test('says nothing of a name with no letter or digit', () {
    for (final name in ['', '👜', '—', '???']) {
      expect(model.traits(foldText(name)), isEmpty, reason: '"$name"');
      expect(model.ruledOut(foldText(name)), isEmpty, reason: '"$name"');
    }
  });

  test('refuses a file that is no model, or part of one', () {
    expect(() => ItemModel(Uint8List(100)), throwsFormatException);
    expect(() => ItemModel(Uint8List.sublistView(file, 0, file.length - 4)), throwsFormatException);
  });
}
