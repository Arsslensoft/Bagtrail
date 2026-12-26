import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/utils/pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The bundled PDF fonts, read from disk: tests run from the project folder.
PdfFonts testPdfFonts() {
  ByteData font(String path) => ByteData.sublistView(File(path).readAsBytesSync());
  return PdfFonts(
    regular: font(PdfFonts.assets.regular),
    bold: font(PdfFonts.assets.bold),
    arabic: font(PdfFonts.assets.arabic),
    arabicBold: font(PdfFonts.assets.arabicBold),
    thai: font(PdfFonts.assets.thai),
    thaiBold: font(PdfFonts.assets.thaiBold),
  );
}

/// Just enough of a JPEG for its frame header to be read: SOI, then a baseline SOF0.
Uint8List fakeJpeg(int width, int height, {int components = 3}) => Uint8List.fromList([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x04, 0x00, 0x00, 0xff, 0xc0, 0x00, 0x11, 0x08, height >> 8, height & 0xff, width >> 8, width & 0xff, //
  components, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xd9,
]);

/// A real JPEG, plain grey, for the PDF package to embed; [fakeJpeg] is too short for it to read.
Uint8List testJpeg(int width, int height) =>
    img.encodeJpg(img.Image(width: width, height: height)..clear(img.ColorRgb8(200, 200, 200)), quality: 50);

/// One page of a PDF, as [PdfReader] reads it.
class PdfPageText {
  const PdfPageText({required this.width, required this.height, required this.lines, required this.runs});

  /// The page size in points, from its media box.
  final double width;
  final double height;

  /// What each baseline says, top to bottom: the runs drawn on it, joined.
  final List<String> lines;

  /// Each piece of text drawn, with the font and size it was drawn in.
  final List<({String font, String text, double size})> runs;
}

/// A PDF written with `compress: false`, read back as a PDF reader would:
/// its objects through the xref table, and the text each page draws,
/// decoded through each font's ToUnicode map.
class PdfReader {
  PdfReader(Uint8List bytes) : source = latin1.decode(bytes);

  final String source;

  /// Each object's text by number, found through the xref table.
  late final Map<int, String> objects = _readObjects();

  late final List<PdfPageText> pages = [
    for (final body in objects.values)
      if (body.contains('/Type/Page/') || body.contains('/Type/Page>>')) _readPage(body),
  ];

  /// Every page's lines, one per line.
  String get text => [for (final page in pages) ...page.lines].join('\n');

  /// Names of the fonts the file embeds.
  List<String> get fontNames => [
    for (final body in objects.values)
      if (body.contains('/Subtype/Type0')) RegExp(r'/BaseFont/([^/\[<>]+)').firstMatch(body)![1]!,
  ];

  int get imageCount => objects.values.where((body) => body.contains('/Subtype/Image')).length;

  ({int start, int count, List<String> entries}) _xref() {
    final start = int.parse(RegExp(r'startxref\n(\d+)\n%%EOF\n?$').firstMatch(source)![1]!);
    final table = RegExp(r'^xref\n0 (\d+)\n').firstMatch(source.substring(start))!;
    final count = int.parse(table[1]!);
    return (start: start, count: count, entries: source.substring(start + table[0]!.length).split('\n').take(count).toList());
  }

  Map<int, String> _readObjects() {
    final (:start, :count, :entries) = _xref();
    return {
      for (var n = 1; n < count; n++)
        n: () {
          final offset = int.parse(entries[n].substring(0, 10));
          return source.substring(offset, source.indexOf('endobj', offset));
        }(),
    };
  }

  /// Checks every xref offset points at its object, the way a PDF reader finds them.
  void expectValidXref() {
    final (:start, :count, :entries) = _xref();
    expect(source.substring(start, start + 4), 'xref');
    for (var n = 1; n < count; n++) {
      final offset = int.parse(entries[n].substring(0, 10));
      expect(source.substring(offset, offset + '$n 0 obj'.length), '$n 0 obj');
    }
  }

  String _stream(String body) => body.substring(body.indexOf('stream\n') + 7, body.lastIndexOf('endstream'));

  Map<int, int> _toUnicode(int fontObject) {
    final font = objects[fontObject]!;
    final cmap = _stream(objects[int.parse(RegExp(r'/ToUnicode (\d+) 0 R').firstMatch(font)![1]!)]!);
    return {
      for (final m in RegExp(r'<([0-9A-F]{4})> <([0-9A-F]{4,})>').allMatches(cmap))
        int.parse(m[1]!, radix: 16): int.parse(m[2]!, radix: 16),
    };
  }

  PdfPageText _readPage(String body) {
    final box = RegExp(r'/MediaBox\[([-\d. ]+)\]').firstMatch(body)![1]!.split(' ').map(double.parse).toList();
    final fonts = {for (final m in RegExp(r'/(F\d+) (\d+) 0 R').allMatches(body)) m[1]!: int.parse(m[2]!)};
    final contents = RegExp(r'/Contents (?:\[([\d R]+)\]|(\d+) 0 R)').firstMatch(body)!;
    final streams = contents[2] != null
        ? [int.parse(contents[2]!)]
        : RegExp(r'(\d+) 0 R').allMatches(contents[1]!).map((m) => int.parse(m[1]!));
    final maps = <String, Map<int, int>>{};
    final names = <String, String>{};
    final runs = <({String font, String text, double size, double y})>[];
    for (final stream in streams) {
      final ops = _stream(objects[stream]!);
      for (final m in RegExp(
        r'BT /(F\d+) ([\d.]+) Tf (?:[-\d.]+ T[cwzLsr] )*([-\d.]+) ([-\d.]+) Td \[<([0-9a-fA-F]*)>\]TJ ET',
      ).allMatches(ops)) {
        final font = m[1]!;
        final map = maps.putIfAbsent(font, () => _toUnicode(fonts[font]!));
        final name = names.putIfAbsent(font, () => RegExp(r'/BaseFont/([^/\[<>]+)').firstMatch(objects[fonts[font]!]!)![1]!);
        final hex = m[5]!;
        final text = String.fromCharCodes([for (var i = 0; i < hex.length; i += 4) map[int.parse(hex.substring(i, i + 4), radix: 16)]!]);
        runs.add((font: name, text: text, size: double.parse(m[2]!), y: double.parse(m[4]!)));
      }
    }
    final lines = <String>[];
    double? y;
    for (final run in runs) {
      if (run.y == y) {
        lines.last += run.text;
      } else {
        lines.add(run.text);
      }
      y = run.y;
    }
    return PdfPageText(
      width: box[2] - box[0],
      height: box[3] - box[1],
      lines: lines,
      runs: [for (final run in runs) (font: run.font, text: run.text, size: run.size)],
    );
  }
}
