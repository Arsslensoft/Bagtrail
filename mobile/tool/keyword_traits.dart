/// Reads what the keyword rules find in each line of the input, for the
/// model's trainer to compare itself with (`ml/train.py`):
///
///     dart run tool/keyword_traits.dart < names.txt
///
/// Prints, for each line, its folded text, a tab, and its traits.
library;

import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/features/customs/keywords.dart';
import 'package:bagtrail/features/customs/traits.dart';

Future<void> main() async {
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final text = foldText(line);
    stdout.writeln('$text\t${withImplied(keywordTraits(text)).map((trait) => trait.json).join(',')}');
  }
}
