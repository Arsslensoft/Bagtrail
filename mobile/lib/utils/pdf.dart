/// The PDFs the app hands out: text, simple tables and JPEG photos, laid out
/// top to bottom on A4 pages, written with the `pdf` package.
///
/// The Capacitor app wrote PDFs by hand in the standard Helvetica fonts,
/// which hold only WinAnsi text, so anything else printed as "?". These
/// embed the bundled fonts in `assets/pdf_fonts/`, each cut down to the
/// characters used: Noto Sans (Latin, Greek and Cyrillic), Noto Sans Arabic
/// and Noto Sans Thai. Every character is printed in the first of them that
/// has it. Arabic letters are joined into the forms they take inside a word,
/// and lines that mix Arabic with other text are put in reading order with a
/// simplified Unicode bidirectional algorithm.
///
/// No bundled font has Chinese, Japanese or Korean, which would add about
/// 16 MB per weight to the app. Each character none of the fonts has prints
/// as U+FFFD, the replacement character (a question mark in a diamond), so
/// the reader sees that something was there, where it was and how long it
/// was, and can't mistake it for punctuation.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// A4, in points.
const pageWidth = 595.28;
const pageHeight = 841.89;
const _margin = 48.0;
const _contentWidth = pageWidth - 2 * _margin;

/// Printed where a character no bundled font has would go.
const _replacement = 0xFFFD;

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

/// One typeface, parsed once to know which characters it has and how wide they are.
class _Face {
  _Face(this.data) : _ttf = pdf.TtfParser(data);

  final ByteData data;
  final pdf.TtfParser _ttf;

  bool supports(int rune) => _ttf.charToGlyphIndexMap.containsKey(rune);

  /// Width of [rune] in ems, as the PDF's widths array holds it: in
  /// thousandths, rounded down, so what is measured is what is drawn.
  double advance(int rune) {
    final glyph = _ttf.charToGlyphIndexMap[rune];
    if (glyph == null || _arabicDiacritics.contains(rune)) return 0;
    final width = _ttf.glyphInfoMap[glyph]?.advanceWidth ?? 0;
    return (width * 1000).truncate() / 1000;
  }
}

/// Arabic vowel marks, which the `pdf` package draws with no width of their own.
const _arabicDiacritics = {
  0x064B,
  0x064C,
  0x064D,
  0x064E,
  0x064F,
  0x0650,
  0x0651,
  0x0652,
  0x0670,
  0xFC5E,
  0xFC5F,
  0xFC60,
  0xFC61,
  0xFC62,
  0xFC63,
};

/// The fonts PDFs are written in. For each character the first one that has
/// it is used: Noto Sans, then Noto Sans Arabic, then Noto Sans Thai.
class PdfFonts {
  PdfFonts({
    required ByteData regular,
    required ByteData bold,
    required ByteData arabic,
    required ByteData arabicBold,
    required ByteData thai,
    required ByteData thaiBold,
  }) : _regular = [_Face(regular), _Face(arabic), _Face(thai)],
       _bold = [_Face(bold), _Face(arabicBold), _Face(thaiBold)];

  /// The bundled font files.
  static const assets = (
    regular: 'assets/pdf_fonts/NotoSans-Regular.ttf',
    bold: 'assets/pdf_fonts/NotoSans-Bold.ttf',
    arabic: 'assets/pdf_fonts/NotoSansArabic-Regular.ttf',
    arabicBold: 'assets/pdf_fonts/NotoSansArabic-Bold.ttf',
    thai: 'assets/pdf_fonts/NotoSansThai-Regular.ttf',
    thaiBold: 'assets/pdf_fonts/NotoSansThai-Bold.ttf',
  );

  static Future<PdfFonts>? _bundled;

  /// The bundled fonts, read from [bundle] (the app's own by default) once.
  static Future<PdfFonts> load({AssetBundle? bundle}) async {
    if (bundle != null) return _read(bundle);
    try {
      return await (_bundled ??= _read(rootBundle));
    } catch (_) {
      _bundled = null;
      rethrow;
    }
  }

  static Future<PdfFonts> _read(AssetBundle bundle) async => PdfFonts(
    regular: await bundle.load(assets.regular),
    bold: await bundle.load(assets.bold),
    arabic: await bundle.load(assets.arabic),
    arabicBold: await bundle.load(assets.arabicBold),
    thai: await bundle.load(assets.thai),
    thaiBold: await bundle.load(assets.thaiBold),
  );

  final List<_Face> _regular;
  final List<_Face> _bold;

  List<_Face> _faces(bool bold) => bold ? _bold : _regular;

  /// Which of the faces prints [rune]: the first that has it.
  int _faceOf(int rune, bool bold) {
    final faces = _faces(bold);
    for (var i = 0; i < faces.length; i++) {
      if (faces[i].supports(rune)) return i;
    }
    return 0;
  }

  bool _printable(int rune, bool bold) => _faces(bold).any((face) => face.supports(rune));

  /// [text] as the PDF prints it, still in reading order: accents composed
  /// with their letters, Arabic letters joined, invisible controls dropped,
  /// and characters no font has swapped for a look-alike or U+FFFD. Line
  /// breaks stay.
  String prepareText(String text, {bool bold = false}) {
    // Decomposed accents (e + combining acute) become one character first.
    final shaped = shapeArabic(unorm.nfc(text).runes.toList());
    final out = StringBuffer();
    for (final rune in shaped) {
      if (rune == 0x0A) {
        out.writeCharCode(rune);
      } else if (_dropped(rune)) {
        continue;
      } else if (_substitutes[rune] case final substitute?) {
        out.write(substitute);
      } else if (_printable(rune, bold)) {
        out.writeCharCode(rune);
      } else if (_lookAlikes[rune] case final lookAlike?) {
        out.write(lookAlike);
      } else {
        out.writeCharCode(_printable(_replacement, bold) ? _replacement : 0x3F);
      }
    }
    return out.toString();
  }

  /// Width of [text] in points.
  double textWidth(String text, double size, {bool bold = false}) => _width(prepareText(text, bold: bold), size, bold);

  double _width(String prepared, double size, bool bold) {
    final faces = _faces(bold);
    var ems = 0.0;
    for (final rune in prepared.runes) {
      ems += faces[_faceOf(rune, bold)].advance(rune);
    }
    return ems * size;
  }

  /// Breaks text into lines no wider than [width], splitting words only when
  /// one alone is too wide. Line breaks are kept. The lines are prepared
  /// (see [prepareText]) and in reading order.
  List<String> wrapText(String text, double width, double size, {bool bold = false}) => [
    for (final line in _wrap(text, width, size, bold)) line.text,
  ];

  List<_Line> _wrap(String text, double width, double size, bool bold) {
    final lines = <_Line>[];
    double measure(String s) => _width(s, size, bold);
    for (final paragraph in prepareText(text, bold: bold).split('\n')) {
      final rtl = _isRightToLeft(paragraph.runes);
      var line = '';
      for (final word in paragraph.split(RegExp(' +')).where((w) => w.isNotEmpty)) {
        final candidate = line.isEmpty ? word : '$line $word';
        if (measure(candidate) <= width) {
          line = candidate;
          continue;
        }
        if (line.isNotEmpty) lines.add(_Line(line, rtl: rtl));
        line = word;
        var runes = line.runes.toList();
        while (measure(line) > width && runes.length > 1) {
          var cut = runes.length - 1;
          while (cut > 1 && measure(String.fromCharCodes(runes, 0, cut)) > width) {
            cut--;
          }
          // Accents and vowel marks stay with their letter.
          while (cut > 1 && _isMark(runes[cut])) {
            cut--;
          }
          lines.add(_Line(String.fromCharCodes(runes, 0, cut), rtl: rtl));
          runes = runes.sublist(cut);
          line = String.fromCharCodes(runes);
        }
      }
      lines.add(_Line(line, rtl: rtl));
    }
    return lines;
  }

  /// A prepared line as it is drawn, left to right, in runs of one face each.
  List<_Run> _runs(_Line line, bool bold) {
    final faces = _faces(bold);
    final runs = <_Run>[];
    var face = -1;
    var text = StringBuffer();
    var ems = 0.0;
    for (final rune in visualOrder(line.text.runes.toList(), rtl: line.rtl)) {
      final next = _faceOf(rune, bold);
      if (next != face && text.isNotEmpty) {
        runs.add(_Run(text.toString(), face, ems));
        text = StringBuffer();
        ems = 0;
      }
      face = next;
      text.writeCharCode(rune);
      ems += faces[face].advance(rune);
    }
    if (text.isNotEmpty) runs.add(_Run(text.toString(), face, ems));
    return runs;
  }

  /// [line] (prepared, in reading order) as it is drawn from left to right.
  @visibleForTesting
  String visualText(String line, {bool bold = false}) {
    final prepared = prepareText(line, bold: bold);
    return String.fromCharCodes(visualOrder(prepared.runes.toList(), rtl: _isRightToLeft(prepared.runes)));
  }
}

class _Line {
  const _Line(this.text, {required this.rtl});

  /// Prepared, in reading order.
  final String text;

  /// The paragraph it belongs to reads right to left.
  final bool rtl;
}

class _Run {
  const _Run(this.text, this.face, this.ems);

  final String text;
  final int face;

  /// Its width in ems.
  final double ems;
}

/// Characters that print nothing, and bidirectional controls, which the
/// line layout below does without.
bool _dropped(int rune) =>
    rune == 0x0D ||
    (rune >= 0x200B && rune <= 0x200F) ||
    (rune >= 0x202A && rune <= 0x202E) ||
    (rune >= 0x2060 && rune <= 0x2064) ||
    (rune >= 0x2066 && rune <= 0x2069) ||
    rune == 0xFEFF;

/// Swapped whatever the fonts have: tabs and the narrow spaces the line layout doesn't measure.
const _substitutes = {0x09: ' ', 0x2009: ' ', 0x202F: ' '};

/// Look-alikes for common characters no bundled font has.
const _lookAlikes = {0x2192: '->', 0x2190: '<-', 0x2194: '<->', 0x2212: '-', 0x2010: '-', 0x2011: '-'};

// ---------------------------------------------------------------------------
// Arabic letters
// ---------------------------------------------------------------------------

enum _Joining { none, right, dual }

/// Each Arabic letter's isolated form and how it joins. The final form is the
/// next code point; letters that join on both sides have the initial and
/// medial forms after that. Arabic Presentation Forms-B, and Forms-A for the
/// Persian and Urdu letters.
const _arabicLetters = <int, (int, _Joining)>{
  0x0621: (0xFE80, _Joining.none),
  0x0622: (0xFE81, _Joining.right),
  0x0623: (0xFE83, _Joining.right),
  0x0624: (0xFE85, _Joining.right),
  0x0625: (0xFE87, _Joining.right),
  0x0626: (0xFE89, _Joining.dual),
  0x0627: (0xFE8D, _Joining.right),
  0x0628: (0xFE8F, _Joining.dual),
  0x0629: (0xFE93, _Joining.right),
  0x062A: (0xFE95, _Joining.dual),
  0x062B: (0xFE99, _Joining.dual),
  0x062C: (0xFE9D, _Joining.dual),
  0x062D: (0xFEA1, _Joining.dual),
  0x062E: (0xFEA5, _Joining.dual),
  0x062F: (0xFEA9, _Joining.right),
  0x0630: (0xFEAB, _Joining.right),
  0x0631: (0xFEAD, _Joining.right),
  0x0632: (0xFEAF, _Joining.right),
  0x0633: (0xFEB1, _Joining.dual),
  0x0634: (0xFEB5, _Joining.dual),
  0x0635: (0xFEB9, _Joining.dual),
  0x0636: (0xFEBD, _Joining.dual),
  0x0637: (0xFEC1, _Joining.dual),
  0x0638: (0xFEC5, _Joining.dual),
  0x0639: (0xFEC9, _Joining.dual),
  0x063A: (0xFECD, _Joining.dual),
  0x0641: (0xFED1, _Joining.dual),
  0x0642: (0xFED5, _Joining.dual),
  0x0643: (0xFED9, _Joining.dual),
  0x0644: (0xFEDD, _Joining.dual),
  0x0645: (0xFEE1, _Joining.dual),
  0x0646: (0xFEE5, _Joining.dual),
  0x0647: (0xFEE9, _Joining.dual),
  0x0648: (0xFEED, _Joining.right),
  // Alef maksura joins on both sides in Unicode, but Forms-B has only its
  // isolated and final forms, and it is nearly always last in a word.
  0x0649: (0xFEEF, _Joining.right),
  0x064A: (0xFEF1, _Joining.dual),
  0x0671: (0xFB50, _Joining.right),
  0x0679: (0xFB66, _Joining.dual),
  0x067E: (0xFB56, _Joining.dual),
  0x0686: (0xFB7A, _Joining.dual),
  0x0688: (0xFB88, _Joining.right),
  0x0691: (0xFB8C, _Joining.right),
  0x0698: (0xFB8A, _Joining.right),
  0x06A4: (0xFB6A, _Joining.dual),
  0x06A9: (0xFB8E, _Joining.dual),
  0x06AF: (0xFB92, _Joining.dual),
  0x06BE: (0xFBAA, _Joining.dual),
  0x06C1: (0xFBA6, _Joining.dual),
  0x06CC: (0xFBFC, _Joining.dual),
  0x06D2: (0xFBAE, _Joining.right),
};

/// Lam followed by these alefs is written as one letter; the final form is the next code point.
const _lamAlef = {0x0622: 0xFEF5, 0x0623: 0xFEF7, 0x0625: 0xFEF9, 0x0627: 0xFEFB};

/// Tatweel and the zero width joiner join to letters on both sides.
bool _joinCausing(int rune) => rune == 0x0640 || rune == 0x200D;

/// Arabic vowel marks and other signs that sit on a letter and don't break a join.
bool _isArabicMark(int rune) =>
    (rune >= 0x0610 && rune <= 0x061A) ||
    (rune >= 0x064B && rune <= 0x065F) ||
    rune == 0x0670 ||
    (rune >= 0x06D6 && rune <= 0x06DC) ||
    (rune >= 0x06DF && rune <= 0x06E4) ||
    rune == 0x06E7 ||
    rune == 0x06E8 ||
    (rune >= 0x06EA && rune <= 0x06ED);

/// Marks that combine with the character before them, in any script the fonts cover.
bool _isMark(int rune) =>
    (rune >= 0x0300 && rune <= 0x036F) ||
    (rune >= 0x0483 && rune <= 0x0489) ||
    _isArabicMark(rune) ||
    rune == 0x0E31 ||
    (rune >= 0x0E34 && rune <= 0x0E3A) ||
    (rune >= 0x0E47 && rune <= 0x0E4E) ||
    (rune >= 0x1AB0 && rune <= 0x1AFF) ||
    (rune >= 0x1DC0 && rune <= 0x1DFF) ||
    (rune >= 0x20D0 && rune <= 0x20FF) ||
    (rune >= 0xFE20 && rune <= 0xFE2F);

/// Arabic letters in the forms they take where they stand: alone, at the
/// start, in the middle or at the end of a word. The fonts have no shaping
/// engine behind them, so the PDF gets the presentation forms themselves.
@visibleForTesting
List<int> shapeArabic(List<int> runes) {
  int? letterAt(int from, int step) {
    for (var i = from; i >= 0 && i < runes.length; i += step) {
      if (!_isArabicMark(runes[i])) return i;
    }
    return null;
  }

  bool joinsForward(int? index) => index != null && (_joinCausing(runes[index]) || _arabicLetters[runes[index]]?.$2 == _Joining.dual);
  bool joinsBack(int? index) =>
      index != null && (_joinCausing(runes[index]) || (_arabicLetters[runes[index]]?.$2 ?? _Joining.none) != _Joining.none);

  final out = <int>[];
  for (var i = 0; i < runes.length; i++) {
    final rune = runes[i];
    final letter = _arabicLetters[rune];
    if (letter == null) {
      out.add(rune);
      continue;
    }
    final (isolated, joining) = letter;
    final afterPrevious = joining != _Joining.none && joinsForward(letterAt(i - 1, -1));
    final next = letterAt(i + 1, 1);
    if (rune == 0x0644 && next != null) {
      if (_lamAlef[runes[next]] case final ligature?) {
        out
          ..add(afterPrevious ? ligature + 1 : ligature)
          ..addAll(runes.sublist(i + 1, next));
        i = next;
        continue;
      }
    }
    final beforeNext = joining == _Joining.dual && joinsBack(next);
    out.add(isolated + (afterPrevious ? 1 : 0) + (beforeNext ? 2 : 0));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Right-to-left lines
// ---------------------------------------------------------------------------

/// Bidirectional character types, as far as the line layout needs them.
enum _Bidi {
  /// Left to right: Latin, Greek, Cyrillic, Thai and the rest.
  l,

  /// Right to left: Arabic and Hebrew letters.
  r,

  /// European digits.
  en,

  /// Arabic-Indic digits.
  an,

  /// Separators inside numbers: `,` `.` `:` `/`.
  cs,

  /// `+` and `-`.
  es,

  /// Currency signs, `%` and the like, which go with a number.
  et,

  /// Combining marks.
  nsm,

  /// Spaces, punctuation and symbols.
  n,
}

_Bidi _bidiType(int c) {
  if ((c >= 0x30 && c <= 0x39) || (c >= 0x06F0 && c <= 0x06F9)) return _Bidi.en;
  if ((c >= 0x0660 && c <= 0x0669) || c == 0x066B || c == 0x066C) return _Bidi.an;
  if (_isMark(c)) return _Bidi.nsm;
  if (c == 0x2C || c == 0x2E || c == 0x2F || c == 0x3A || c == 0xA0 || c == 0x060C) return _Bidi.cs;
  if (c == 0x2B || c == 0x2D || c == 0x2212) return _Bidi.es;
  if (c == 0x23 || c == 0x24 || c == 0x25 || (c >= 0xA2 && c <= 0xA5) || c == 0xB0 || c == 0xB1 || c == 0x066A || c == 0x2030) {
    return _Bidi.et;
  }
  if (c >= 0x20A0 && c <= 0x20CF) return _Bidi.et;
  if ((c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFE)) return _Bidi.r;
  if (c < 0x30 ||
      (c >= 0x3A && c <= 0x40) ||
      (c >= 0x5B && c <= 0x60) ||
      (c >= 0x7B && c <= 0xBF) ||
      c == 0xD7 ||
      c == 0xF7 ||
      (c >= 0x2000 && c <= 0x2BFF) ||
      (c >= 0x3000 && c <= 0x303F) ||
      (c >= 0xFFF0 && c <= 0xFFFF)) {
    return _Bidi.n;
  }
  return _Bidi.l;
}

/// Whether a paragraph reads right to left: its first letter is Arabic or Hebrew.
bool _isRightToLeft(Iterable<int> runes) {
  for (final rune in runes) {
    switch (_bidiType(rune)) {
      case _Bidi.l:
        return false;
      case _Bidi.r:
        return true;
      default:
        continue;
    }
  }
  return false;
}

/// Brackets swap in right-to-left text, so "(" still opens.
const _mirrored = {
  0x28: 0x29,
  0x29: 0x28,
  0x3C: 0x3E,
  0x3E: 0x3C,
  0x5B: 0x5D,
  0x5D: 0x5B,
  0x7B: 0x7D,
  0x7D: 0x7B,
  0xAB: 0xBB,
  0xBB: 0xAB,
  0x2039: 0x203A,
  0x203A: 0x2039,
};

/// One line of [runes], in reading order, in the order it is drawn from
/// left to right: the Unicode bidirectional algorithm (UAX #9) for a line
/// without embeddings, which is all the app's text has. [rtl] is the
/// paragraph's direction.
@visibleForTesting
List<int> visualOrder(List<int> runes, {required bool rtl}) {
  final n = runes.length;
  if (n == 0) return const [];
  final types = [for (final rune in runes) _bidiType(rune)];
  final outer = rtl ? _Bidi.r : _Bidi.l;
  if (!rtl && !types.contains(_Bidi.r) && !types.contains(_Bidi.an)) return runes;

  // W1: a mark takes the type of what it sits on.
  for (var i = 0; i < n; i++) {
    if (types[i] == _Bidi.nsm) types[i] = i == 0 ? outer : types[i - 1];
  }
  // W2: European digits after Arabic letters are Arabic numbers.
  var strong = outer;
  for (var i = 0; i < n; i++) {
    final t = types[i];
    if (t == _Bidi.l || t == _Bidi.r) {
      strong = t;
    } else if (t == _Bidi.en && strong == _Bidi.r) {
      types[i] = _Bidi.an;
    }
  }
  // W4: one separator between two numbers of a kind is part of them.
  for (var i = 1; i < n - 1; i++) {
    final before = types[i - 1];
    if (before != types[i + 1]) continue;
    if (types[i] == _Bidi.es && before == _Bidi.en) types[i] = _Bidi.en;
    if (types[i] == _Bidi.cs && (before == _Bidi.en || before == _Bidi.an)) types[i] = before;
  }
  // W5: currency signs and the like next to European digits are part of the number.
  for (var i = 0; i < n; i++) {
    if (types[i] != _Bidi.et) continue;
    var end = i;
    while (end < n && types[end] == _Bidi.et) {
      end++;
    }
    if ((i > 0 && types[i - 1] == _Bidi.en) || (end < n && types[end] == _Bidi.en)) {
      types.fillRange(i, end, _Bidi.en);
    }
    i = end - 1;
  }
  // W6: the separators and signs left over are neutral.
  for (var i = 0; i < n; i++) {
    if (types[i] == _Bidi.es || types[i] == _Bidi.cs || types[i] == _Bidi.et) types[i] = _Bidi.n;
  }
  // W7: European digits in left-to-right text are left to right.
  strong = outer;
  for (var i = 0; i < n; i++) {
    final t = types[i];
    if (t == _Bidi.l || t == _Bidi.r) {
      strong = t;
    } else if (t == _Bidi.en && strong == _Bidi.l) {
      types[i] = _Bidi.l;
    }
  }
  // N1, N2: neutrals between two runs of one direction take it (numbers count
  // as right to left here); the others take the paragraph's.
  _Bidi direction(_Bidi t) => t == _Bidi.l ? _Bidi.l : _Bidi.r;
  for (var i = 0; i < n; i++) {
    if (types[i] != _Bidi.n) continue;
    var end = i;
    while (end < n && types[end] == _Bidi.n) {
      end++;
    }
    final before = i == 0 ? outer : direction(types[i - 1]);
    final after = end == n ? outer : direction(types[end]);
    types.fillRange(i, end, before == after ? before : outer);
    i = end - 1;
  }
  // I1, I2: embedding levels.
  final levels = [
    for (final t in types)
      rtl
          ? (t == _Bidi.r ? 1 : 2)
          : t == _Bidi.l
          ? 0
          : t == _Bidi.r
          ? 1
          : 2,
  ];
  // L2: reverse every run at each level, from the highest to the lowest odd one.
  final order = List.generate(n, (i) => i);
  final highest = levels.reduce(math.max);
  final lowestOdd = levels.where((level) => level.isOdd).fold(highest + 1, math.min);
  for (var level = highest; level >= lowestOdd; level--) {
    for (var i = 0; i < n; i++) {
      if (levels[order[i]] < level) continue;
      var end = i;
      while (end < n && levels[order[end]] >= level) {
        end++;
      }
      order.setRange(i, end, order.sublist(i, end).reversed);
      i = end;
    }
  }
  // L4: mirrored brackets in right-to-left runs.
  return [
    for (final i in order)
      if (levels[i].isOdd) _mirrored[runes[i]] ?? runes[i] else runes[i],
  ];
}

// ---------------------------------------------------------------------------
// Photos
// ---------------------------------------------------------------------------

/// Width, height and colour channels of a baseline or progressive JPEG, from its frame header.
({int width, int height, int components})? jpegSize(Uint8List bytes) {
  if (bytes.length < 2 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < bytes.length) {
    if (bytes[i] != 0xFF) return null;
    final marker = bytes[i + 1];
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    // SOF0–SOF15, except DHT (C4), JPG (C8) and DAC (CC).
    if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
      return (height: (bytes[i + 5] << 8) | bytes[i + 6], width: (bytes[i + 7] << 8) | bytes[i + 8], components: bytes[i + 9]);
    }
    i += 2 + length;
  }
  return null;
}

/// Grey, RGB and CMYK JPEGs: what the `pdf` package embeds as they are.
const _colourChannels = {1, 3, 4};

/// A photo to place, with its caption.
class PdfImage {
  const PdfImage({required this.jpeg, this.caption});

  /// JPEG bytes.
  final Uint8List jpeg;
  final String? caption;
}

enum ColumnAlign { left, right }

class TableColumn {
  const TableColumn(this.label, this.width, {this.align = ColumnAlign.left});

  final String label;

  /// Share of the content width.
  final double width;
  final ColumnAlign align;
}

// ---------------------------------------------------------------------------
// The document
// ---------------------------------------------------------------------------

/// Lays content out from the top of the first A4 page, adding pages as
/// needed, the way the Capacitor app's `PdfDocument` did.
class PdfDocument {
  /// [footer] goes at the bottom of every page, with the page number.
  /// [compress] off writes the page contents as they are, for tests to read.
  PdfDocument(this.fonts, {this.footer, bool compress = true})
    : _doc = pdf.PdfDocument(compress: compress, version: pdf.PdfVersion.pdf_1_4) {
    _addPage();
  }

  final PdfFonts fonts;
  final String? footer;
  final pdf.PdfDocument _doc;
  final List<pdf.PdfGraphics> _pages = [];
  final Map<(int, bool), pdf.PdfTtfFont> _embedded = {};
  double _y = 0;
  Future<Uint8List>? _bytes;

  pdf.PdfGraphics get _page => _pages.last;

  /// How many pages there are so far.
  int get pageCount => _pages.length;

  void _addPage() {
    final page = pdf.PdfPage(_doc, pageFormat: const pdf.PdfPageFormat(pageWidth, pageHeight));
    _pages.add(page.getGraphics());
    _y = pageHeight - _margin;
  }

  /// Starts a new page unless [height] more points fit on this one.
  void _ensure(double height) {
    if (_y - height < _margin + (footer != null ? 18 : 0)) _addPage();
  }

  /// The face, embedded the first time it is used, so a PDF carries only the fonts it needs.
  pdf.PdfTtfFont _font(int face, bool bold) =>
      _embedded.putIfAbsent((face, bold), () => pdf.PdfTtfFont(_doc, fonts._faces(bold)[face].data));

  static pdf.PdfColor _grey(double grey) => pdf.PdfColor(grey, grey, grey);

  /// Draws [line] with its baseline at [baseline], from [left]. Right-aligned
  /// text, and right-to-left text in a [width] it can be aligned in, ends at
  /// `left + width` instead.
  void _drawLine(
    pdf.PdfGraphics page,
    _Line line,
    double left,
    double baseline,
    double size,
    bool bold,
    double grey, {
    double? width,
    bool alignRight = false,
  }) {
    final runs = fonts._runs(line, bold);
    if (runs.isEmpty) return;
    final lineWidth = runs.fold(0.0, (sum, run) => sum + run.ems) * size;
    var x = width != null && (alignRight || line.rtl) ? left + width - lineWidth : left;
    page.setFillColor(_grey(grey));
    for (final run in runs) {
      page.drawString(_font(run.face, bold), size, run.text, x, baseline);
      x += run.ems * size;
    }
  }

  void _rule(double y, double grey, double width) => _page
    ..setStrokeColor(_grey(grey))
    ..setLineWidth(width)
    ..drawLine(_margin, y, pageWidth - _margin, y)
    ..strokePath();

  void space(double points) => _y -= points;

  void text(String text, {double size = 10.5, bool bold = false, double grey = 0, double indent = 0}) {
    final leading = size * 1.35;
    final width = _contentWidth - indent;
    for (final line in fonts._wrap(text, width, size, bold)) {
      _ensure(leading);
      _y -= leading;
      _drawLine(_page, line, _margin + indent, _y + size * 0.25, size, bold, grey, width: width);
    }
  }

  void title(String text) {
    this.text(text, size: 20, bold: true);
    space(2);
  }

  void heading(String text) {
    _ensure(48);
    space(14);
    this.text(text, size: 13, bold: true);
    rule();
    space(4);
  }

  void rule([double grey = 0.8]) {
    space(3);
    _rule(_y, grey, 0.6);
  }

  /// Label and value pairs; pairs without a value are left out.
  void fields(List<(String, String?)> pairs) => table(
    const [TableColumn('', 0.32), TableColumn('', 0.68)],
    [
      for (final (label, value) in pairs)
        if (value != null && value.isNotEmpty) [label, value],
    ],
    header: false,
    boldFirstColumn: true,
  );

  void table(List<TableColumn> columns, List<List<String>> rows, {bool header = true, bool boldFirstColumn = false, double size = 9.5}) {
    final leading = size * 1.35;
    final widths = [for (final column in columns) column.width * _contentWidth];
    final xs = <double>[];
    var x = _margin;
    for (final width in widths) {
      xs.add(x);
      x += width;
    }
    const pad = 4.0;

    void drawRow(List<String> cells, bool Function(int column) bold, double grey) {
      final wrapped = [for (final (col, cell) in cells.indexed) fonts._wrap(cell, widths[col] - 2 * pad, size, bold(col))];
      final height = wrapped.map((lines) => lines.length).fold(0, math.max) * leading + 4;
      _ensure(height);
      for (final (col, lines) in wrapped.indexed) {
        for (final (n, line) in lines.indexed) {
          _drawLine(
            _page,
            line,
            xs[col] + pad,
            _y - (n + 1) * leading + size * 0.25,
            size,
            bold(col),
            grey,
            width: widths[col] - 2 * pad,
            alignRight: columns[col].align == ColumnAlign.right,
          );
        }
      }
      _y -= height;
    }

    if (header) {
      drawRow([for (final column in columns) column.label], (_) => true, 0.35);
      rule(0.6);
      space(2);
    }
    for (final row in rows) {
      drawRow(row, (col) => boldFirstColumn && col == 0, 0);
      _rule(_y + 1, 0.9, 0.4);
    }
  }

  /// Photos in rows of up to [perRow], each with its caption under it. Unreadable images are skipped.
  void photos(List<PdfImage> images, {int perRow = 3, double maxHeight = 170}) {
    const gap = 10.0;
    const captionSize = 8.0;
    final cellWidth = (_contentWidth - gap * (perRow - 1)) / perRow;
    final placed = <(PdfImage, pdf.PdfImage)>[];
    for (final image in images) {
      final size = jpegSize(image.jpeg);
      if (size == null || size.width <= 0 || size.height <= 0 || !_colourChannels.contains(size.components)) continue;
      try {
        placed.add((image, pdf.PdfImage.jpeg(_doc, image: image.jpeg)));
      } catch (_) {
        // A frame header that reads but a file that doesn't: leave it out.
      }
    }

    for (var start = 0; start < placed.length; start += perRow) {
      final row = [
        for (final (image, embedded) in placed.skip(start).take(perRow))
          (
            embedded: embedded,
            // Turned as the camera says, which the pdf package does when it draws the photo.
            scale: math.min(cellWidth / embedded.width, maxHeight / embedded.height),
            captionLines: image.caption == null || image.caption!.isEmpty
                ? const <_Line>[]
                : fonts._wrap(image.caption!, cellWidth, captionSize, false),
          ),
      ];
      final imageHeight = row.map((r) => r.embedded.height * r.scale).fold(0.0, math.max);
      final captionHeight = row.map((r) => r.captionLines.length).fold(0, math.max) * captionSize * 1.3;
      _ensure(imageHeight + captionHeight + gap);
      for (final (i, r) in row.indexed) {
        final x = _margin + i * (cellWidth + gap);
        final w = r.embedded.width * r.scale;
        final h = r.embedded.height * r.scale;
        _page.drawImage(r.embedded, x, _y - h, w, h);
        for (final (n, line) in r.captionLines.indexed) {
          _drawLine(_page, line, x, _y - imageHeight - (n + 1) * captionSize * 1.3 + 2, captionSize, false, 0.35, width: cellWidth);
        }
      }
      _y -= imageHeight + captionHeight + gap;
    }
  }

  /// The finished file. The footers go on once the page count is known.
  Future<Uint8List> toBytes() => _bytes ??= () {
    final footer = this.footer;
    if (footer != null) {
      final total = _pages.length;
      for (final (i, page) in _pages.indexed) {
        // One line, as long as it is: the page number must not wrap away.
        final text = fonts.prepareText('$footer  ·  Page ${i + 1} of $total').replaceAll('\n', ' ');
        _drawLine(page, _Line(text, rtl: _isRightToLeft(text.runes)), _margin, _margin - 20, 8, false, 0.45);
      }
    }
    return _doc.save();
  }();
}
