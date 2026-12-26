import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/found_tag/store.dart';
import 'package:bagtrail/features/found_tag/tag_art.dart';
import 'package:bagtrail/features/found_tag/tag_output.dart';
import 'package:bagtrail/features/found_tag/types.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../helpers/pdf_reader.dart';
import '../luggage/bag_helpers.dart';
import 'found_tag_harness.dart';

final _code = foundTagCode(sampleTag);

void main() {
  group('foundTagCode', () {
    test('is a contact card with the number and address a finder can use', () {
      expect(_code.split('\r\n'), [
        'BEGIN:VCARD',
        'VERSION:3.0',
        'N:;Sam (bag owner);;;',
        'FN:Sam (bag owner)',
        'TEL;TYPE=CELL:+447700900123',
        'EMAIL:sam@example.com',
        r'NOTE:Lost bag: Black Samsonite\nReward offered',
        'END:VCARD',
        '',
      ]);
    });

    test('leaves out what the owner left out', () {
      final code = foundTagCode(const FoundTagFields(label: 'Red duffel', email: 'sam@example.com'));

      expect(code, allOf(contains('FN:Bag owner\r\n'), contains('NOTE:Lost bag: Red duffel\r\n'), isNot(contains('TEL'))));
    });

    test('keeps text from breaking out of its line', () {
      final code = foundTagCode(
        const FoundTagFields(label: r'Red; big, C:\bag', ownerName: 'Sam;Jo', phone: '+447700900123', note: 'One\r\nTEL:+4400000'),
      );

      expect(code, contains(r'NOTE:Lost bag: Red\; big\, C:\\bag\nOne\nTEL:+4400000'));
      expect(code, contains(r'FN:Sam\;Jo (bag owner)'));
      expect(RegExp('^TEL', multiLine: true).allMatches(code), hasLength(1));
    });

    test('prints in squares a phone can read, even with every field full', () {
      for (final letter in ['x', 'é', 'ش']) {
        final full = FoundTagFields(
          label: letter * foundTagLimits.label,
          ownerName: letter * foundTagLimits.ownerName,
          phone: '+${'1' * 15}',
          email: '${'x' * (foundTagLimits.email - 4)}@x.y',
          note: letter * foundTagLimits.note,
        );
        final squareMm = tagWidthMm * 216 / tagWidth / tagQrModules(foundTagCode(full)).count;
        expect(squareMm, greaterThan(0.5), reason: letter);
      }
    });
  });

  group('phoneProblem', () {
    test('takes numbers a finder abroad can call', () {
      for (final phone in ['', '+44 7700 900123', '+216 20 123 456', '0033 6 12 34 56 78', '+1 (555) 010-9999']) {
        expect(phoneProblem(phone), isNull, reason: phone);
      }
      expect(dialablePhone('0033 6 12 34 56 78'), '+33612345678');
    });

    test('asks for the country code, or a number', () {
      expect(phoneProblem('07700 900123'), contains('country code'));
      for (final phone in ['call me', '+12', '+44 7700 900123 ext 4', '+${'1' * 20}']) {
        expect(phoneProblem(phone), 'That is not a phone number.', reason: phone);
      }
    });
  });

  group('FoundTagStore', () {
    test('keeps a tag per bag, and starts the next from the last made', () {
      final store = FoundTagStore(RecordStore.memory());
      expect(store.latest, isNull);

      store
        ..save(sampleTag)
        ..save(
          FoundTag.of(
            const FoundTagFields(label: 'Backpack', email: 'jo@example.com'),
            luggageId: 'bag-2',
            createdAt: '2026-11-01T09:00:00.000Z',
          ),
        );
      expect([for (final tag in store.tags()) tag.luggageId], ['bag-1', 'bag-2']);
      expect(store.latest?.email, 'jo@example.com');
      expect(store.tagOf('bag-1')?.toJson(), sampleTag.toJson());

      store.remove('bag-2');
      expect(store.tagOf('bag-2'), isNull);
      expect(store.latest?.ownerName, 'Sam');
    });

    test('reads a damaged record as none', () {
      expect(FoundTagStore(RecordStore.memory({StorageKeys.foundTags: 'not json'})).tags(), isEmpty);
    });
  });

  group('tag output', () {
    test('names the saved image after the bag', () {
      expect(tagImageFileName('Big suitcase'), 'If_found_Big_suitcase.png');
      expect(tagImageFileName('Βαλίτσα'), 'If_found_bag.png');
    });

    testWidgets('saves the tag as an image, 1200 × 1760', (tester) async {
      final sharer = FakeSharer();
      final result = await tester.runAsync(() => shareTagImage(sharer, _code, 'Big suitcase'));

      expect(result, ShareResult.shared);
      final (file, copy) = sharer.shared.single;
      expect((file.fileName, file.mimeType, file.folder), ('If_found_Big_suitcase.png', 'image/png', 'found-tags'));
      expect((copy.title, copy.text), ('If found tag', 'Print this and put it on Big suitcase.'));
      final header = ByteData.sublistView(file.bytes);
      expect(file.bytes.sublist(1, 4), utf8.encode('PNG'));
      expect((header.getUint32(16), header.getUint32(20)), (1200, 1760));
    });

    testWidgets('shows the tag, and says what is on it', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: TagArt(code: _code, width: 240)),
        ),
      );
      expect(find.bySemanticsLabel('If found tag with your contact details'), findsOneWidget);
      expect(tester.getSize(find.byType(TagArt)), const Size(240, 352));
    });

    group('printing', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      late TagArtFonts fonts;

      setUpAll(() async => fonts = await TagArtFonts.load());

      test('prints the tag at its real size, 60 × 88 mm, on the printer’s paper', () async {
        for (final paper in [PdfPageFormat.a4, PdfPageFormat.letter]) {
          final art = TagArtPdf(code: _code, fonts: fonts);
          final doc = pw.Document(compress: false, version: PdfVersion.pdf_1_4)
            ..addPage(tagPrintPage(art, paper, captionFont: fonts.regular));
          final pdf = PdfReader(await doc.save());

          final page = pdf.pages.single;
          expect(page.width, closeTo(paper.width, 0.01));
          expect(page.height, closeTo(paper.height, 0.01));
          expect(art.box!.width / PdfPageFormat.mm, closeTo(60, 0.001));
          expect(art.box!.height / PdfPageFormat.mm, closeTo(88, 0.001));
          // The art is drawn to that size: its 30-unit heading is 30/300 of 60 mm tall.
          expect(page.runs.firstWhere((r) => r.text == 'IF FOUND').size, closeTo(30 * tagWidthPoints / tagWidth, 0.001));
        }
      });

      test('prints the art and how to cut it out', () async {
        final pdf = PdfReader(await buildTagPrintPdf(_code, PdfPageFormat.a4, fonts, compress: false));
        final words = pdf.pages.single.runs.map((r) => r.text).toList();
        expect(
          words,
          containsAll(['IF FOUND', 'Scan to reach the owner', 'Your camera shows how to call or write.', 'No app or connection needed.']),
        );
        expect(words.join(' '), contains(tagCutHint));
        // The owner's details are in the code alone, not in words anyone near the bag could read.
        expect(words.join(' '), isNot(contains('7700')));
        expect(pdf.fontNames, containsAll(['Geist-Bold', 'Geist-SemiBold', 'Geist-Regular']));
        pdf.expectValidXref();
      });
    });
  });
}
