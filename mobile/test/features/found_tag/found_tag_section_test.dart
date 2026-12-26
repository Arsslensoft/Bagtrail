import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/features/found_tag/found_tag_form_sheet.dart';
import 'package:bagtrail/features/found_tag/found_tag_qr_sheet.dart';
import 'package:bagtrail/features/found_tag/types.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'found_tag_harness.dart';

Finder _inForm(String text) => find.descendant(of: find.byType(FoundTagFormSheet), matching: find.text(text));

Finder _field(String label) => find.descendant(of: find.byType(FoundTagFormSheet), matching: find.widgetWithText(TextField, label));

String _value(WidgetTester tester, String label) => tester.widget<TextField>(_field(label)).controller!.text;

const _look = 'What the bag looks like';
const _name = 'Your first name (optional)';
const _phone = 'Phone number';
const _email = 'Email address';
const _note = 'Note for the finder (optional)';

void main() {
  late FoundTagWorld world;

  setUp(() => world = FoundTagWorld());

  group('if found tag', () {
    testWidgets('makes a tag named after the bag, with the owner’s details, and shows it ready to print', (tester) async {
      await world.pumpSection(tester);
      await tapVisible(tester, find.text('Create tag'));

      expect(find.text('New if found tag'), findsOneWidget);
      expect(find.textContaining('Anyone who scans the tag can read all of this'), findsOneWidget);
      expect(_value(tester, _look), 'Big suitcase');
      await tester.enterText(_field(_name), 'Sam');
      await tester.enterText(_field(_phone), '+44 7700 900123');
      await tester.enterText(_field(_note), 'Reward offered');
      await tapVisible(tester, _inForm('Create tag'));

      expect(find.byType(FoundTagQrSheet), findsOneWidget);
      expect(find.bySemanticsLabel('If found tag with your contact details'), findsOneWidget);
      final tag = world.store.tagOf('bag-1')!;
      expect((tag.label, tag.ownerName, tag.phone, tag.email, tag.note), ('Big suitcase', 'Sam', '+44 7700 900123', '', 'Reward offered'));

      await tapVisible(tester, find.text('Done'));
      expect(find.text('What finders see · Belongs to Sam'), findsOneWidget);
      expect(find.text('+44 7700 900123'), findsOneWidget);
      expect(find.text('Reward offered'), findsOneWidget);
    });

    testWidgets('asks for what a finder needs before it makes one', (tester) async {
      await world.pumpSection(tester);
      await tapVisible(tester, find.text('Create tag'));

      await tester.enterText(_field(_look), '  ');
      await tapVisible(tester, _inForm('Create tag'));
      expect(_inForm('Give the finder a way to recognise the bag.'), findsOneWidget);
      expect(_inForm('Add a phone number or an email address, or nobody can reach you.'), findsOneWidget);
      expect(world.store.tags(), isEmpty);

      await tester.enterText(_field(_look), 'Red duffel');
      await tester.enterText(_field(_phone), '07700 900123');
      await tester.enterText(_field(_email), 'sam at example');
      await tester.pumpAndSettle();
      expect(_inForm('Give the finder a way to recognise the bag.'), findsNothing);
      expect(_inForm('Start with + and the country code, so a finder abroad can call.'), findsOneWidget);
      expect(_inForm('That is not an email address.'), findsOneWidget);

      await tester.enterText(_field(_phone), '');
      await tester.enterText(_field(_email), 'sam@example.com');
      await tapVisible(tester, _inForm('Create tag'));
      expect(find.byType(FoundTagQrSheet), findsOneWidget);
    });

    testWidgets('starts the next bag’s tag from the details on the last one', (tester) async {
      world.store.save(sampleTag);
      await world.pumpSection(tester, luggageId: 'bag-2');
      await tapVisible(tester, find.text('Create tag'));

      expect(
        [
          for (final field in [_look, _name, _phone, _email, _note]) _value(tester, field),
        ],
        ['Backpack', 'Sam', '+44 7700 900123', 'sam@example.com', 'Reward offered'],
      );
    });

    testWidgets('changes what finders see, and says to print the tag again', (tester) async {
      world.store.save(sampleTag);
      await world.pumpSection(tester);
      await tapVisible(tester, find.bySemanticsLabel('Edit'));

      expect(find.text('Edit if found tag'), findsOneWidget);
      await tester.enterText(_field(_phone), '+33 6 12 34 56 78');
      await tapVisible(tester, _inForm('Save'));

      expect(find.byType(FoundTagQrSheet), findsOneWidget);
      expect(find.text('Print the tag again: the old one still has the old details.'), findsOneWidget);
      final tag = world.store.tagOf('bag-1')!;
      expect((tag.phone, tag.createdAt), ('+33 6 12 34 56 78', foundStamp));
    });

    testWidgets('shows nothing to print when an edit changes nothing', (tester) async {
      world.store.save(sampleTag);
      await world.pumpSection(tester);
      await tapVisible(tester, find.bySemanticsLabel('Edit'));
      await tapVisible(tester, _inForm('Save'));

      expect(find.byType(FoundTagFormSheet), findsNothing);
      expect(find.byType(FoundTagQrSheet), findsNothing);
    });

    testWidgets('asks before it forgets a tag, and says the printed one still works', (tester) async {
      world.store.save(sampleTag);
      await world.pumpSection(tester);
      await tapVisible(tester, find.bySemanticsLabel('Remove tag'));

      expect(find.textContaining('a printed tag still shows your contact details'), findsOneWidget);
      await tapVisible(tester, find.text('Remove'));

      expect(find.text('Create tag'), findsOneWidget);
      expect(world.store.tagOf('bag-1'), isNull);
    });

    testWidgets('prints the tag and saves it as an image', (tester) async {
      world.store.save(sampleTag);
      await world.pumpSection(tester);
      await tapVisible(tester, find.text('Show QR tag'));

      await tapVisible(tester, find.text('Print'));
      expect(world.printer.printed, [foundTagCode(sampleTag)]);

      await tester.tap(find.text('Save image'));
      // Drawing the PNG happens outside the fake clock.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pumpAndSettle();
      final (file, copy) = world.sharer.shared.single;
      expect((file.fileName, file.mimeType, file.folder), ('If_found_Big_suitcase.png', 'image/png', 'found-tags'));
      expect(Uint8List.sublistView(file.bytes, 1, 4), utf8.encode('PNG'));
      expect(copy.text, 'Print this and put it on Big suitcase.');
    });
  });
}
