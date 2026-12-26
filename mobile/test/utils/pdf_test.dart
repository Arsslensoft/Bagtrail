import 'dart:typed_data';

import 'package:bagtrail/utils/pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pdf_reader.dart';

String _chars(List<int> codes) => String.fromCharCodes(codes);

void main() {
  final fonts = testPdfFonts();

  // "مرحبا" joined, then as it is drawn from left to right.
  final marhaba = _chars([0xFEE3, 0xFEAE, 0xFEA3, 0xFE92, 0xFE8E]);
  final marhabaDrawn = _chars([0xFE8E, 0xFE92, 0xFEA3, 0xFEAE, 0xFEE3]);

  group('prepareText', () {
    test('keeps Western European text and the euro sign', () {
      expect(fonts.prepareText('Café €5 “ok” – Müller'), 'Café €5 “ok” – Müller');
    });

    test('joins decomposed accents, swaps arrows and marks what it cannot show', () {
      expect(fonts.prepareText('Cafe\u0301'), 'Café');
      expect(fonts.prepareText('LHR → NRT'), 'LHR -> NRT');
      expect(fonts.prepareText('東京'), '\uFFFD\uFFFD');
    });

    test('keeps Greek, Cyrillic and Thai as they are', () {
      expect(fonts.prepareText('Καλημέρα Привет สวัสดี'), 'Καλημέρα Привет สวัสดี');
      expect(fonts.prepareText('Καλημέρα Привет', bold: true), 'Καλημέρα Привет');
    });

    test('joins Arabic letters, with lam and alef as one', () {
      expect(fonts.prepareText('مرحبا'), marhaba);
      expect(fonts.prepareText('سلام'), _chars([0xFEB3, 0xFEFC, 0xFEE1]));
      expect(fonts.prepareText('لا'), _chars([0xFEFB]));
      // Hamza never joins; vowel marks don't break a join.
      expect(fonts.prepareText('بَب'), _chars([0xFE91, 0x064E, 0xFE90]));
      expect(fonts.prepareText('ماء'), _chars([0xFEE3, 0xFE8E, 0xFE80]));
    });

    test('drops tabs, carriage returns and invisible controls', () {
      expect(fonts.prepareText('a\tb\r\nc\u200Bd\u202Ee'), 'a b\ncde');
    });
  });

  group('visualText', () {
    test('puts Arabic in a left-to-right line in reading order, numbers left to right', () {
      expect(fonts.visualText('Notes: مرحبا 123'), 'Notes: 123 $marhabaDrawn');
    });

    test('reads a right-to-left paragraph from the right, with brackets that still open', () {
      expect(fonts.visualText('مرحبا (Ali)'), '(Ali) $marhabaDrawn');
      // Digits after Arabic letters are Arabic numbers, which keep no currency sign (rules W2 and W5).
      expect(fonts.visualText('مرحبا €12.50'), '12.50€ $marhabaDrawn');
      expect(fonts.visualText('مرحبا ١٢'), '١٢ $marhabaDrawn');
    });

    test('leaves text without Arabic alone', () {
      expect(fonts.visualText('LHR – NRT (12:40)'), 'LHR – NRT (12:40)');
    });
  });

  group('wrapText', () {
    test('breaks at spaces to fit the width', () {
      final lines = fonts.wrapText('The quick brown fox jumps over the lazy dog', 100, 10);
      expect(lines.length, greaterThan(1));
      for (final line in lines) {
        expect(fonts.textWidth(line, 10), lessThanOrEqualTo(100));
      }
      expect(lines.join(' '), 'The quick brown fox jumps over the lazy dog');
    });

    test('splits a word too long for one line, and keeps line breaks', () {
      expect(fonts.wrapText('A\nB', 100, 10), ['A', 'B']);
      final lines = fonts.wrapText('x' * 60, 50, 10);
      expect(lines.join(), 'x' * 60);
      for (final line in lines) {
        expect(fonts.textWidth(line, 10), lessThanOrEqualTo(50));
      }
    });

    test('measures Arabic and Thai in their own fonts', () {
      expect(fonts.textWidth('สวัสดี', 10), greaterThan(0));
      expect(fonts.textWidth('مرحبا', 10), greaterThan(0));
      // Thai vowel marks sit on their letter and take no room.
      expect(fonts.textWidth('สวัสดี', 10), fonts.textWidth('สวสด', 10));
    });
  });

  group('jpegSize', () {
    test('reads the frame header', () {
      expect(jpegSize(fakeJpeg(1600, 1200)), (width: 1600, height: 1200, components: 3));
    });

    test('rejects what is not a JPEG', () {
      expect(jpegSize(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47])), isNull);
    });
  });

  group('PdfDocument', () {
    test('writes a well-formed PDF with text, a table, photos and page numbers', () async {
      final doc = PdfDocument(fonts, footer: 'Footer text', compress: false)
        ..title('Baggage claim')
        ..heading('Contents')
        ..table(
          const [TableColumn('Item', 0.7), TableColumn('Total', 0.3, align: ColumnAlign.right)],
          [
            ['Camera (Sony)', '€649.90'],
          ],
        )
        ..photos([
          PdfImage(jpeg: testJpeg(400, 300), caption: 'Camera'),
          PdfImage(jpeg: Uint8List.fromList([1, 2, 3]), caption: 'Not a JPEG'),
        ]);
      final bytes = await doc.toBytes();
      final pdf = PdfReader(bytes);

      expect(pdf.source.startsWith('%PDF-1.4\n'), isTrue);
      for (final text in ['Baggage claim', 'Camera (Sony)', '€649.90', 'Footer text  ·  Page 1 of 1']) {
        expect(pdf.text, contains(text));
      }
      expect(pdf.pages.single.lines, contains('Camera'));
      expect(pdf.text, isNot(contains('Not a JPEG')));
      // Only the readable JPEG is embedded.
      expect(pdf.imageCount, 1);
      expect(pdf.source, matches(RegExp(r'/Width ?400')));
      expect(pdf.source, matches(RegExp(r'/Height ?300')));
      pdf.expectValidXref();
    });

    test('starts new pages as the content grows', () async {
      final doc = PdfDocument(fonts, footer: 'Footer', compress: false);
      for (var i = 0; i < 120; i++) {
        doc.text('Line $i');
      }
      final pdf = PdfReader(await doc.toBytes());

      expect(pdf.pages.length, inInclusiveRange(3, 9));
      expect(pdf.text, contains('Footer  ·  Page 1 of ${pdf.pages.length}'));
      expect(pdf.pages.last.lines, contains('Line 119'));
      pdf.expectValidXref();
    });

    test('lays text out on A4 pages', () async {
      final pdf = PdfReader(await (PdfDocument(fonts, compress: false)..text('Hello')).toBytes());
      expect((pdf.pages.single.width, pdf.pages.single.height), (595.28, 841.89));
    });

    test('prints Latin, Greek, Cyrillic, Arabic and Thai, and marks what no font has', () async {
      final doc = PdfDocument(fonts, compress: false)
        ..text('Café Καλημέρα Привет')
        ..text('مرحبا')
        ..text('สวัสดีครับ')
        ..text('東京 Tower')
        ..title('Привет مرحبا');
      final pdf = PdfReader(await doc.toBytes());

      expect(pdf.pages.single.lines, ['Café Καλημέρα Привет', marhabaDrawn, 'สวัสดีครับ', '\uFFFD\uFFFD Tower', 'Привет $marhabaDrawn']);
      expect(
        pdf.fontNames,
        unorderedEquals(['NotoSans-Regular', 'NotoSansArabic-Regular', 'NotoSansThai-Regular', 'NotoSans-Bold', 'NotoSansArabic-Bold']),
      );
      expect(pdf.pages.single.runs.where((r) => r.text == marhabaDrawn).map((r) => r.font), [
        'NotoSansArabic-Regular',
        'NotoSansArabic-Bold',
      ]);
    });

    test('embeds only the fonts the text needs', () async {
      final pdf = PdfReader(await (PdfDocument(fonts, compress: false)..text('Plain text')).toBytes());
      expect(pdf.fontNames, ['NotoSans-Regular']);
    });

    test('compresses by default', () async {
      final doc = PdfDocument(fonts, footer: 'Footer')..text('Hello ' * 200);
      final bytes = await doc.toBytes();
      expect(bytes.length, lessThan(40000));
      expect(String.fromCharCodes(bytes.take(9)), '%PDF-1.4\n');
    });
  });

  group('PdfFonts.load', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('reads the bundled fonts from the app', () async {
      final bundled = await PdfFonts.load();
      expect(bundled.prepareText('Привет مرحبا สวัสดี'), 'Привет $marhaba สวัสดี');
    });
  });
}
