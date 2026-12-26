import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/app_storage.dart';

/// One line of text the phone read off a photo.
class OcrLine {
  const OcrLine(this.text, {this.confidence = 0});

  final String text;

  /// 0 to 1, as the recogniser reports it; 0 where it reports none.
  final double confidence;

  @override
  bool operator ==(Object other) => other is OcrLine && other.text == text && other.confidence == confidence;

  @override
  int get hashCode => Object.hash(text, confidence);

  @override
  String toString() => 'OcrLine($text, $confidence)';
}

/// Reads the text on a photo. Tests replace it.
abstract interface class TextReader {
  /// The lines of text on the JPEG [bytes], or null when the phone can't read text.
  Future<List<OcrLine>?> recognizeText(Uint8List bytes);
}

/// Reads text with what each phone has for it: Apple's Vision on iOS
/// (TextReaderChannel.swift), ML Kit's built-in model on Android
/// (TextReaderChannel.kt). Nothing leaves the phone.
class PhoneTextReader implements TextReader {
  PhoneTextReader(this._storage);

  static const _channel = MethodChannel('com.arsslensoft.bagtrail/text_reader');

  final AppStorage _storage;

  @override
  Future<List<OcrLine>?> recognizeText(Uint8List bytes) async {
    // Both read encoded images, and which way up they are, from a file.
    File? file;
    try {
      final dir = await _storage.shareFolder('tag-guard-ocr');
      file = File('${dir.path}${Platform.pathSeparator}${generateId()}.jpg');
      await file.writeAsBytes(bytes, flush: true);
      final lines = await _channel.invokeListMethod<Object?>('readText', {'path': file.path});
      return [
        for (final line in lines ?? const [])
          if (asMap(line) case {'text': final String text, 'confidence': final double? confidence})
            OcrLine(text, confidence: confidence ?? 0),
      ];
    } on Object catch (err) {
      debugPrint('Could not read the text on the photo: $err');
      return null;
    } finally {
      try {
        await file?.delete();
      } on FileSystemException {
        // Already gone; the cache is emptied by the system anyway.
      }
    }
  }
}

final textReaderProvider = Provider<TextReader>((ref) => PhoneTextReader(ref.watch(appStorageProvider)));

/// A check-in scale's unit.
enum WeightUnit { kg, lb }

/// What a scale display reads, as the record keeps it.
class ScaleReading {
  const ScaleReading({required this.weightKg, required this.reading, required this.unit, required this.confidence});

  final double weightKg;

  /// The figure as the display showed it.
  final String reading;
  final WeightUnit unit;

  /// `low` when the figure had no unit and no decimal point, so the traveller should look twice.
  final ReadingConfidence confidence;

  @override
  bool operator ==(Object other) =>
      other is ScaleReading &&
      other.weightKg == weightKg &&
      other.reading == reading &&
      other.unit == unit &&
      other.confidence == confidence;

  @override
  int get hashCode => Object.hash(weightKg, reading, unit, confidence);

  @override
  String toString() => 'ScaleReading($weightKg kg, "$reading", ${unit.name}, ${confidence.name})';
}

enum ReadingConfidence { high, low }

const _lbToKg = 0.45359237;

/// Letters recognisers mistake for digits on LED and LCD displays.
const _confusable = {'O': '0', 'o': '0', 'I': '1', 'l': '1', '|': '1', 'S': '5', 'B': '8', 'Z': '2'};

final _token = RegExp(r'^([\dOoIl|SBZ.]+?)(kgs?|lbs?|k9)?$', caseSensitive: false);
final _misread = RegExp('[OoIl|SBZ]');

/// A word that is a number apart from a few misread letters (`2O.5`, `1S.Bkg`) becomes that number; other words stay.
String _fixToken(String token) {
  final match = _token.firstMatch(token);
  if (match == null || !match.group(1)!.contains(RegExp(r'\d'))) return token;
  return match.group(1)!.replaceAllMapped(_misread, (m) => _confusable[m[0]]!) + (match.group(2) ?? '');
}

final _splitDecimal = RegExp(r'([\dOoIlSBZ])\s*[.,·]\s*(?=[\dOoIlSBZ])');

/// Joins a decimal point read with spaces or as a comma, then fixes misread letters word by word.
String _fixDigits(String text) {
  final joined = text.replaceAllMapped(_splitDecimal, (m) => '${m[1]}.');
  // Split on runs of whitespace, keeping them, as `split(/(\s+)/)` does.
  final out = StringBuffer();
  var last = 0;
  for (final space in RegExp(r'\s+').allMatches(joined)) {
    out
      ..write(_fixToken(joined.substring(last, space.start)))
      ..write(space[0]);
    last = space.end;
  }
  out.write(_fixToken(joined.substring(last)));
  return out.toString();
}

final _weight = RegExp(r'(?<![\w.:])(\d{1,3})(?:\.(\d{1,2}))?(?![\d:])\s*(kgs?|lbs?|k9)?(?![a-z])', caseSensitive: false);
final _letter = RegExp('[a-z]', caseSensitive: false);

/// The weight a check-in scale shows, from the text read off its photo, or
/// null when nothing looks like one. Candidates with a unit or a decimal
/// point win; times, flight numbers and long numbers are ignored. The
/// traveller still confirms the figure.
ScaleReading? weightFromText(List<OcrLine> lines) {
  ScaleReading? best;
  double? bestScore;
  for (final line in lines) {
    final text = _fixDigits(line.text);
    for (final match in _weight.allMatches(text)) {
      final whole = match[0]!;
      final integer = match[1]!;
      final fraction = match[2];
      final rawUnit = match[3];
      // Flight numbers and codes glued to letters (TK1883) are not weights.
      if (match.start > 0 && _letter.hasMatch(text[match.start - 1])) continue;
      final unit = rawUnit != null && rawUnit.toLowerCase().startsWith('lb') ? WeightUnit.lb : WeightUnit.kg;
      var value = double.parse(fraction != null ? '$integer.$fraction' : integer);
      var score = (rawUnit != null ? 4 : 0) + (fraction != null ? 3 : 0) + line.confidence;
      // A seven-segment display's decimal point is easy to miss: 234 is more likely 23.4 than 234 kg.
      if (fraction == null && rawUnit == null && integer.length == 3 && value > 100) {
        value /= 10;
        score -= 1;
      }
      final kg = unit == WeightUnit.lb ? value * _lbToKg : value;
      if (!(kg >= 0.5 && kg <= 60)) continue;
      // A line that holds little else is the display itself.
      if (text.trim().length <= whole.length + 4) score += 1;
      if (bestScore == null || score > bestScore) {
        bestScore = score;
        best = ScaleReading(
          weightKg: _roundTenth(kg),
          reading: whole.trim(),
          unit: unit,
          confidence: rawUnit != null || fraction != null ? ReadingConfidence.high : ReadingConfidence.low,
        );
      }
    }
  }
  return best;
}

/// [value] to one decimal, rounding halves up as `Math.round` does.
double _roundTenth(double value) => (value * 10 + 0.5).floorToDouble() / 10;

final _tagDigits = RegExp(r'(?<!\d)(\d[\d ]{8,13}\d)(?!\d)');

/// A 10-digit bag tag number printed on the photo (`0 220 123456` or `0220123456`), or null.
String? tagFromText(List<OcrLine> lines) {
  for (final line in lines) {
    for (final match in _tagDigits.allMatches(_fixDigits(line.text))) {
      final digits = match[1]!.replaceAll(' ', '');
      if (digits.length == 10) return digits;
    }
  }
  return null;
}
