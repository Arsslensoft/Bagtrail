/// The trained model that reads what an item is from its name, run in plain
/// Dart. `ml/reader.py` does the same steps and writes the file; the golden
/// scores `ml/measure.py` keeps hold the two together (item_model_test.dart).
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'traits.dart';

/// Words and numbers, in any script, with the marks that belong to a letter.
final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final _digits = RegExp(r'\p{Nd}+', unicode: true);

/// Whether [rune] is written without spaces, as in Chinese and Japanese: each
/// such sign counts as a word.
bool _isSign(int rune) =>
    (rune >= 0x3005 && rune <= 0x3007) ||
    (rune >= 0x3040 && rune <= 0x30ff) ||
    (rune >= 0x31f0 && rune <= 0x31ff) ||
    (rune >= 0x3400 && rune <= 0x4dbf) ||
    (rune >= 0x4e00 && rune <= 0x9fff) ||
    (rune >= 0xf900 && rune <= 0xfaff) ||
    (rune >= 0x20000 && rune <= 0x3ffff);

/// FNV-1a over the UTF-8 bytes of [text].
int _hash(String text) {
  var value = 0x811C9DC5;
  for (final byte in utf8.encode(text)) {
    value = ((value ^ byte) * 0x01000193) & 0xFFFFFFFF;
  }
  return value;
}

/// The words of [folded], a text folded by `foldText`, at most [most], each as
/// the rows of a table of [size] that stand for it: the word itself and its
/// pieces of three to five letters. A sign of Chinese or Japanese is a word,
/// read with the signs beside it.
List<List<int>> itemWords(String folded, {required int size, required int most}) {
  final words = <List<int>>[];
  for (final match in _word.allMatches(folded)) {
    final runes = match[0]!.runes.toList();
    var start = 0;
    for (var i = 0; i < runes.length && words.length < most; i++) {
      if (!_isSign(runes[i])) continue;
      if (start < i) words.add(_letters(String.fromCharCodes(runes, start, i), size));
      words.add(_signs(runes, i, size));
      start = i + 1;
    }
    if (start < runes.length) words.add(_letters(String.fromCharCodes(runes, start), size));
    if (words.length >= most) return words.sublist(0, most);
  }
  return words;
}

List<int> _letters(String word, int size) {
  final plain = word.replaceAll(_digits, '0');
  final rows = <int>{_hash('w $word') % size, if (plain != word) _hash('w $plain') % size};
  final letters = '<$plain>'.runes.toList();
  // A piece as long as the word says nothing the word doesn't.
  for (var length = 3; length <= 5 && length < letters.length; length++) {
    for (var start = 0; start + length <= letters.length; start++) {
      rows.add(_hash(String.fromCharCodes(letters, start, start + length)) % size);
    }
  }
  return rows.toList();
}

List<int> _signs(List<int> runes, int at, int size) {
  final rows = <int>{};
  for (var end = at + 1; end <= at + 3 && end <= runes.length && _isSign(runes[end - 1]); end++) {
    rows.add(_hash('s ${String.fromCharCodes(runes, at, end)}') % size);
  }
  if (at > 0 && _isSign(runes[at - 1])) rows.add(_hash('b ${String.fromCharCodes(runes, at - 1, at + 1)}') % size);
  return rows.toList();
}

/// Weights and biases that turn each row of numbers into another.
class _Layer {
  _Layer(this.weights, this.biases) : from = weights.length ~/ biases.length;

  final Float32List weights;
  final Float32List biases;
  final int from;

  Float32List run(Float32List input) {
    final to = biases.length;
    final rows = input.length ~/ from;
    final output = Float32List(rows * to);
    for (var row = 0; row < rows; row++) {
      final at = row * to;
      output.setAll(at, biases);
      for (var i = 0; i < from; i++) {
        final value = input[row * from + i];
        if (value == 0) continue;
        final weight = i * to;
        for (var j = 0; j < to; j++) {
          output[at + j] += value * weights[weight + j];
        }
      }
    }
    return output;
  }
}

/// Brings each row to the same mean and spread, then scales and shifts it.
class _Norm {
  _Norm(this.gains, this.biases);

  final Float32List gains;
  final Float32List biases;

  Float32List run(Float32List input) {
    final width = gains.length;
    final output = Float32List(input.length);
    for (var at = 0; at < input.length; at += width) {
      var mean = 0.0, spread = 0.0;
      for (var i = 0; i < width; i++) {
        mean += input[at + i];
      }
      mean /= width;
      for (var i = 0; i < width; i++) {
        final off = input[at + i] - mean;
        spread += off * off;
      }
      final scale = 1 / math.sqrt(spread / width + 1e-5);
      for (var i = 0; i < width; i++) {
        output[at + i] = (input[at + i] - mean) * scale * gains[i] + biases[i];
      }
    }
    return output;
  }
}

/// A transformer layer: each word looks at the others, then is worked on alone.
class _Block {
  _Block(this.heads, this.norm1, this.query, this.key, this.value, this.join, this.norm2, this.up, this.down);

  final int heads;
  final _Norm norm1;
  final _Layer query, key, value, join;
  final _Norm norm2;
  final _Layer up, down;

  void run(Float32List x) {
    final seen = _look(norm1.run(x));
    for (var i = 0; i < x.length; i++) {
      x[i] += seen[i];
    }
    final inner = up.run(norm2.run(x));
    for (var i = 0; i < inner.length; i++) {
      if (inner[i] < 0) inner[i] = 0;
    }
    final worked = down.run(inner);
    for (var i = 0; i < x.length; i++) {
      x[i] += worked[i];
    }
  }

  Float32List _look(Float32List x) {
    final width = query.from;
    final rows = x.length ~/ width;
    final size = width ~/ heads;
    final (q, k, v) = (query.run(x), key.run(x), value.run(x));
    final mixed = Float32List(x.length);
    final weights = Float64List(rows);
    for (var head = 0; head < heads; head++) {
      final start = head * size;
      for (var row = 0; row < rows; row++) {
        final from = row * width + start;
        var most = double.negativeInfinity;
        for (var other = 0; other < rows; other++) {
          final to = other * width + start;
          var sum = 0.0;
          for (var i = 0; i < size; i++) {
            sum += q[from + i] * k[to + i];
          }
          weights[other] = sum /= math.sqrt(size);
          if (sum > most) most = sum;
        }
        var total = 0.0;
        for (var other = 0; other < rows; other++) {
          total += weights[other] = math.exp(weights[other] - most);
        }
        for (var other = 0; other < rows; other++) {
          final to = other * width + start;
          final weight = weights[other] / total;
          for (var i = 0; i < size; i++) {
            mixed[from + i] += weight * v[to + i];
          }
        }
      }
    }
    return join.run(mixed);
  }
}

/// Scores each trait an item may have, from 0 to 1.
class ItemModel implements TraitModel {
  ItemModel._({
    required this.names,
    required this.thresholds,
    required this.words,
    required Float32List scales,
    required Int8List table,
    required _Layer project,
    required Float32List places,
    required List<_Block> blocks,
    required _Norm norm,
    required _Layer output,
  }) : _traits = [for (final name in names) ItemTrait.fromJson(name)],
       _scales = scales,
       _table = table,
       _project = project,
       _places = places,
       _blocks = blocks,
       _norm = norm,
       _output = output;

  /// Reads the file `ml/reader.py` writes. Throws a [FormatException] when
  /// [file] isn't one.
  factory ItemModel(Uint8List file) {
    // A copy, so that its numbers sit where the views below need them.
    final bytes = Uint8List.fromList(file);
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 44 || ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'BTIM' || data.getUint32(4, Endian.little) != 2) {
      throw const FormatException('Not an item model');
    }
    final [rows, embed, width, heads, inner, layers, words, outputs, length] = [
      for (var at = 8; at < 44; at += 4) data.getUint32(at, Endian.little),
    ];
    var at = 44;
    Uint8List take(int count) {
      if (count < 0 || at + count > bytes.length) throw const FormatException('An item model cut short');
      return Uint8List.sublistView(bytes, at, at += count);
    }

    Float32List floats(int count) => Float32List.sublistView(take(count * 4));
    Int8List small(int count) => Int8List.sublistView(take(count));
    _Layer layer(int from, int to) {
      final scales = floats(to);
      final rounded = small(from * to);
      take(-at % 4);
      final weights = Float32List(from * to);
      for (var i = 0; i < weights.length; i++) {
        weights[i] = rounded[i] * scales[i % to];
      }
      return _Layer(weights, floats(to));
    }

    _Norm norm() => _Norm(floats(width), floats(width));

    final names = ascii.decode(take(length)).trimRight().split(',');
    if (names.length != outputs) throw const FormatException('Not an item model');
    final model = ItemModel._(
      names: names,
      thresholds: floats(outputs),
      words: words,
      scales: floats(rows),
      table: small(rows * embed),
      project: layer(embed, width),
      places: floats((words + 1) * width),
      blocks: [
        for (var i = 0; i < layers; i++)
          _Block(
            heads,
            norm(),
            layer(width, width),
            layer(width, width),
            layer(width, width),
            layer(width, width),
            norm(),
            layer(width, inner),
            layer(inner, width),
          ),
      ],
      norm: norm(),
      output: layer(width, outputs),
    );
    if (at != bytes.length) throw const FormatException('An item model with more after it');
    return model;
  }

  /// What each score is about, by the traits' names.
  final List<String> names;

  /// The least of each score that counts.
  final List<double> thresholds;

  /// The most words read, from the start of a text.
  final int words;

  /// The rows of its table of word pieces.
  int get size => _scales.length;

  final List<ItemTrait?> _traits;
  final Float32List _scales;
  final Int8List _table;
  final _Layer _project;
  final Float32List _places;
  final List<_Block> _blocks;
  final _Norm _norm;
  final _Layer _output;

  /// The scores of [folded], a text folded by `foldText`, in [names]' order.
  List<double> scores(String folded) => _scoresOf(itemWords(folded, size: size, most: words));

  List<double> _scoresOf(List<List<int>> read) {
    final embed = _table.length ~/ _scales.length;
    final vectors = Float32List(read.length * embed);
    for (final (i, rows) in read.indexed) {
      for (final row in rows) {
        final scale = _scales[row] / rows.length;
        for (var j = 0; j < embed; j++) {
          vectors[i * embed + j] += _table[row * embed + j] * scale;
        }
      }
    }
    final width = _norm.gains.length;
    // The first place is no word's: the answer is read there.
    final x = Float32List.fromList(Float32List.sublistView(_places, 0, (read.length + 1) * width));
    final projected = _project.run(vectors);
    for (var i = 0; i < projected.length; i++) {
      x[width + i] += projected[i];
    }
    for (final block in _blocks) {
      block.run(x);
    }
    return [for (final value in _output.run(_norm.run(Float32List.sublistView(x, 0, width)))) 1 / (1 + math.exp(-value))];
  }

  /// The last texts' answers, since a trip's items are read again whenever one
  /// of them changes.
  final _read = <String, ({Set<ItemTrait> has, Set<ItemTrait> hasNot})>{};

  @override
  Set<ItemTrait> traits(String text) => _answer(text).has;

  @override
  Set<ItemTrait> ruledOut(String text) => _answer(text).hasNot;

  /// Says nothing of a text with no letter or digit, such as "👜": the scores
  /// mean nothing without a word to read.
  ({Set<ItemTrait> has, Set<ItemTrait> hasNot}) _answer(String text) {
    if (_read[text] case final known?) return known;
    final read = itemWords(text, size: size, most: words);
    final scores = read.isEmpty ? const <double>[] : _scoresOf(read);
    if (_read.length >= 1000) _read.clear();
    return _read[text] = (
      has: {
        for (final (i, score) in scores.indexed)
          if (score >= thresholds[i]) ?_traits[i],
      },
      hasNot: {
        for (final (i, score) in scores.indexed)
          if (score < itemModelDoubt) ?_traits[i],
      },
    );
  }
}

/// Below this score the model is sure that an item doesn't have a trait.
/// `ml/measure.py` measures with the same number.
const itemModelDoubt = 0.02;

const itemModelAsset = 'assets/models/items.bin';

/// The model the app ships, read once when first needed.
final itemModelProvider = FutureProvider<ItemModel>((ref) async => ItemModel(Uint8List.sublistView(await rootBundle.load(itemModelAsset))));
