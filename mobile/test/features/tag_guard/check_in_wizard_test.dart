import 'dart:convert';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/location.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../fakes/fake_camera.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

/// The card on screen for the bag called [name].
Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name)).first;

void main() {
  late GuardFakes fakes;
  late FakeCamera camera;
  late FakeScanner scanner;

  Future<ProviderContainer> open(WidgetTester tester, {JsonMap? record, JsonMap settings = const {}, RawPosition? position}) async {
    usePhoneSize(tester);
    fakes = GuardFakes(position: position);
    camera = FakeCamera();
    scanner = FakeScanner();
    final (container, _) = await pumpApp(
      tester,
      location: Routes.checkIn('trip-1'),
      storage: guardStorage(
        trips: [
          makeTrip(
            change: (t) => t.copyWith(flightNumber: 'TK1883', toAirportCode: 'FRA'),
          ),
        ],
        luggages: [
          makeLuggage(
            id: 'bag-1',
            name: 'Big suitcase',
            products: [makeProduct(name: 'Nutella')],
          ),
          makeLuggage(id: 'bag-2', name: 'Duffel'),
        ],
        record: record,
        settings: settings,
      ),
      overrides: [...fakes.overrides, camera.asOverride, ...scanner.overrides],
    );
    await tester.pumpAndSettle();
    return container;
  }

  AppButton button(WidgetTester tester, String label) => tester.widget<AppButton>(find.widgetWithText(AppButton, label));

  group('the check-in wizard', () {
    testWidgets('records two bags at home and seals them there, then seals the desk with no camera, and sends', (tester) async {
      final container = await open(tester, position: airportPosition);
      GuardStore store() => container.read(guardStoreProvider);

      // 1. Pick both bags, at home.
      await tapText(tester, 'Big suitcase');
      await tapText(tester, 'Duffel');
      await tapText(tester, 'Next: photos of 2 bags');

      // 2. One session walks through each bag open, then its seal, then the whole bag.
      expect(find.text('Photograph each bag at home'), findsOneWidget);
      await tapText(tester, 'Open the camera');
      for (final shot in [
        'Big suitcase · Packed',
        'Big suitcase · Seal',
        'Big suitcase · Bag',
        'Duffel · Packed',
        'Duffel · Seal',
        'Duffel · Bag',
      ]) {
        expect(find.text(shot), findsOneWidget);
        await emitCapture(tester);
        await tester.pumpAndSettle();
      }
      expect(find.text('Duffel · Bag'), findsNothing);
      await tapText(tester, 'Next: details');

      // 3. A weight on the home scale and a numbered zip tie.
      await tester.enterText(fieldLabelled('Weight of Big suitcase in kilograms'), '23,4');
      await tapOn(tester, find.descendant(of: _card('Big suitcase'), matching: find.text('Zip tie')));
      await tester.enterText(fieldLabelled('Seal number on Big suitcase'), 'A123');
      await tapText(tester, 'Next: seal at home');

      // 4. Sealed at home, before the airport, and signed.
      expect(find.text('Seal it before you leave'), findsOneWidget);
      await tapText(tester, 'Seal and sign');
      final home = currentSeal(store().getGuardRecord('trip-1'))!;
      expect(find.text('Signed on your phone · key ${shortKey(home.signature!)}'), findsOneWidget);
      expect(find.text("The time is your phone's. Nobody else has confirmed it."), findsOneWidget);
      final homeManifest = jsonDecode(home.manifest) as Map<String, Object?>;
      expect(homeManifest['stage'], 'home');
      expect(homeManifest.containsKey('desk'), isFalse);
      final homeBags = (homeManifest['bags']! as List).cast<Map<String, Object?>>();
      expect(homeBags[0], containsPair('homeWeightKg', 23.4));
      expect([for (final photo in homeBags[0]['photos']! as List) (photo as Map)['kind']], ['packed', 'closure', 'bag']);
      // Nothing taken at home says where the traveller lives.
      final photos = [for (final bag in store().getGuardRecord('trip-1').bags) ...bag.photos];
      expect(photos, hasLength(6));
      expect(photos.every((photo) => photo.location == null), isTrue);
      await tapText(tester, 'Next: at the desk');

      // 5. At the desk, no camera: the desk, a stub for each bag and a weight typed off the scale.
      expect(find.text('At the check-in desk'), findsOneWidget);
      expect(find.text('Open the camera'), findsNothing);
      await tester.enterText(fieldLabelled('Check-in desk number'), '42');
      await tapText(tester, 'Scan a claim stub');
      await scanner.emitScan(tester, '0220123456', format: ScanFormat.itf);
      await tester.pumpAndSettle();
      expect(find.text('Which bag is this stub for?'), findsOneWidget);
      await tapOn(tester, find.widgetWithText(AppCard, 'Big suitcase'));
      await tapText(tester, 'Scan a claim stub');
      await scanner.emitScan(tester, '0220654321', format: ScanFormat.itf);
      await tester.pumpAndSettle();
      expect(find.text('0 220 654321 added to Duffel.'), findsOneWidget);
      await tester.enterText(fieldLabelled('Weight of Big suitcase on the desk scale'), '23,6');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tapText(tester, 'Next: seal');

      // 6. Sealed again, after the seal at home, and signed on the phone.
      await tapText(tester, 'Seal and sign');
      final record = store().getGuardRecord('trip-1');
      final seal = currentSeal(record)!;
      expect(seal.version, 2);
      expect(find.text('Signed on your phone · key ${shortKey(seal.signature!)}'), findsOneWidget);
      // One key for both seals.
      expect(seal.signature!.publicKey, home.signature!.publicKey);
      expect(seal.signature!.signature, isNot(home.signature!.signature));
      // The seal at home stays, signed, in the history.
      expect(record.seals.first.sha256, home.sha256);
      expect(record.seals.first.signature, isNotNull);
      final manifest = jsonDecode(seal.manifest) as Map<String, Object?>;
      expect(manifest.containsKey('stage'), isFalse);
      expect(manifest['previous'], {'version': 1, 'sha256': home.sha256});
      expect((manifest['desk']! as Map)['desk'], '42');
      expect((manifest['desk']! as Map)['location'], isNotNull);
      final bags = (manifest['bags']! as List).cast<Map<String, Object?>>();
      expect(bags[0], containsPair('name', 'Big suitcase'));
      expect(bags[0], containsPair('tagNumber', '0220123456'));
      expect(bags[0], containsPair('tagFrom', 'scan'));
      expect(bags[0], containsPair('weightKg', 23.6));
      expect(bags[0], containsPair('weightFrom', 'typed'));
      expect(bags[0], containsPair('homeWeightKg', 23.4));
      expect(bags[0]['closure'], {'kind': 'zip-tie', 'number': 'A123'});
      expect(bags[1], containsPair('name', 'Duffel'));
      expect(bags[1], containsPair('tagNumber', '0220654321'));
      expect(bags[1], containsPair('tagFrom', 'scan'));
      expect(verifyChain(record.events), (ok: true, brokenAt: null));
      expect(record.events.where((e) => e.type == 'unsealed').single.data, {'version': 1, 'for': 'desk'});
      await tapText(tester, 'Next: send it');

      // 7. The contact is a name, set once; the file goes out through the share sheet.
      await tapText(tester, 'Add');
      await tapText(tester, 'Save contact');
      expect(find.text('Add their name.'), findsOneWidget);
      await tester.enterText(fieldLabelled('Their name'), 'Maria Silva');
      await tapText(tester, 'Save contact');
      await tapText(tester, 'Send to Maria');

      final shared = fakes.sharer.shared.single;
      expect(shared.file.fileName, startsWith('Bag_record_'));
      expect(utf8.decode(shared.file.bytes), contains(seal.signature!.signature));
      expect(shared.copy.text, startsWith('Hi Maria, this is the record of my checked bags'));
      expect(shared.copy.text, contains('Fingerprint: ${seal.sha256}'));
      expect(shared.copy.text, isNot(contains('http')));
      expect(fakes.links.opened, isEmpty);
      // It went out, but only the traveller knows who to.
      expect(currentSeal(store().getGuardRecord('trip-1'))?.sharedAt, isNotNull);
      expect(currentSeal(store().getGuardRecord('trip-1'))?.sentTo, isNull);
      expect(find.text('Did it go to Maria Silva?'), findsOneWidget);
      await tapText(tester, 'Yes');
      expect(currentSeal(store().getGuardRecord('trip-1'))?.sentTo, 'Maria Silva');
      expect(find.textContaining(RegExp(r'^Sent at .*\. A copy went to Maria Silva\.$')), findsOneWidget);
    });

    testWidgets('will not seal until every picked bag has a photo, and only suggests the rest', (tester) async {
      await open(
        tester,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'photos': [photoJson('p1')],
            },
            {'luggageId': 'bag-2', 'checked': true, 'photos': <Object?>[]},
          ],
        }),
      );

      // Picks up at the photos, where something is missing.
      expect(find.text('Photograph each bag at home'), findsOneWidget);
      await tapText(tester, 'Next: details');
      await tapText(tester, 'Next: seal at home');

      // At home, the seal waits for the photo, and suggests the rest.
      await reveal(tester, find.text('Take a photo of Duffel.'));
      expect(find.text('Take a photo of Duffel.'), findsOneWidget);
      await reveal(tester, find.text('Photograph Duffel open and packed, before you close it.'));
      expect(find.text('Photograph Duffel open and packed, before you close it.'), findsOneWidget);
      expect(button(tester, 'Seal and sign').onPressed, isNull);

      // Skipped, at the desk, it still does.
      await tapText(tester, 'Skip');
      await tapText(tester, 'Seal now, add stubs later');
      await reveal(tester, find.text('Take a photo of Duffel.'));
      expect(find.text('Take a photo of Duffel.'), findsOneWidget);
      await reveal(tester, find.text('Add the tag number for Big suitcase when you get the claim stub.'));
      expect(find.text('Add the tag number for Big suitcase when you get the claim stub.'), findsOneWidget);
      expect(button(tester, 'Seal and sign').onPressed, isNull);
    });

    testWidgets('sends with no contact set, and suggests emailing it the same day', (tester) async {
      final container = await open(
        tester,
        record: guardRecordJson({
          'selected': ['bag-1'],
          'desk': {'desk': '42'},
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'photos': [photoJson('p1')],
            },
          ],
        }),
      );

      // At the desk with no stub yet, so it picks up there.
      expect(find.text('At the check-in desk'), findsOneWidget);
      await tapText(tester, 'Seal now, add stubs later');
      await tapText(tester, 'Seal and sign');
      await tapText(tester, 'Next: send it');
      expect(find.textContaining('Email it today to someone you trust, and to yourself.'), findsOneWidget);

      // Closed without picking an app: nothing went.
      fakes.sharer.result = ShareResult.cancelled;
      await tapText(tester, 'Send the record');
      expect(currentSeal(container.read(guardStoreProvider).getGuardRecord('trip-1'))?.sharedAt, isNull);

      fakes.sharer.result = ShareResult.shared;
      await tapText(tester, 'Send the record');
      expect(fakes.sharer.shared.last.copy.text, startsWith('This is the record of my checked bags'));
      expect(find.textContaining(RegExp(r'^Sent at [^.]*\.$')), findsOneWidget);
      expect(currentSeal(container.read(guardStoreProvider).getGuardRecord('trip-1'))?.sharedAt, isNotNull);
    });

    testWidgets('keeps where the desk is only from a fresh fix, on going on to the seal, never on going back', (tester) async {
      final container = await open(
        tester,
        position: airportPosition,
        record: guardRecordJson({
          'selected': ['bag-1'],
          'desk': <String, Object?>{},
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'photos': [photoJson('p1')],
            },
          ],
        }),
      );
      DeskInfo? desk() => container.read(guardStoreProvider).getGuardRecord('trip-1').desk;

      // Back from the desk keeps the number typed, but not where the phone is.
      expect(find.text('At the check-in desk'), findsOneWidget);
      await tester.enterText(fieldLabelled('Check-in desk number'), '42');
      await tester.tap(find.bySemanticsLabel('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Seal it before you leave'), findsOneWidget);
      expect(desk()?.desk, '42');
      expect(desk()?.location, isNull);

      // On to the seal, the fix found at the desk a minute ago goes in.
      await tapText(tester, 'Skip');
      await tapText(tester, 'Seal now, add stubs later');
      expect(desk()?.location?.at, isoString(airportPosition.timestamp));
    });

    for (final (how, close) in <(String, Future<void> Function(WidgetTester tester))>[
      ('with its close button', (tester) => tester.tap(find.bySemanticsLabel('Close'))),
      // As the system's back gesture or a link elsewhere does, without the wizard's own buttons.
      ('from outside', (tester) async => GoRouter.of(tester.element(find.text('At the check-in desk'))).go(Routes.home)),
    ]) {
      testWidgets('keeps the desk number typed when the wizard is closed $how', (tester) async {
        final container = await open(
          tester,
          position: airportPosition,
          record: guardRecordJson({
            'selected': ['bag-1'],
            'desk': <String, Object?>{},
            'bags': [
              {
                'luggageId': 'bag-1',
                'checked': true,
                'photos': [photoJson('p1')],
              },
            ],
          }),
        );

        await tester.enterText(fieldLabelled('Check-in desk number'), '17');
        await close(tester);
        await tester.pumpAndSettle();

        expect(find.text('At the check-in desk'), findsNothing);
        final desk = container.read(guardStoreProvider).getGuardRecord('trip-1').desk;
        expect(desk?.desk, '17');
        // Only the number: where the phone is waits for the seal.
        expect(desk?.location, isNull);
      });
    }

    testWidgets('leaves out a fix that is no longer fresh, and clears one saved before', (tester) async {
      // Found two hours ago, when the desk step opened at home, say.
      final atHome = (latitude: 51.5, longitude: -0.1, accuracy: 10.0, timestamp: DateTime.utc(2026, 10, 15, 6));
      final container = await open(
        tester,
        position: atHome,
        record: guardRecordJson({
          'selected': ['bag-1'],
          'desk': {
            'desk': '42',
            'location': {'lat': 51.5, 'lon': -0.1, 'accuracyM': 10, 'at': '2026-10-14T19:00:00.000Z'},
          },
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'photos': [photoJson('p1')],
            },
          ],
        }),
      );

      await tapText(tester, 'Seal now, add stubs later');
      await tapText(tester, 'Seal and sign');

      final record = container.read(guardStoreProvider).getGuardRecord('trip-1');
      expect(record.desk?.desk, '42');
      expect(record.desk?.location, isNull);
      final manifest = jsonDecode(currentSeal(record)!.manifest) as Map<String, Object?>;
      expect(manifest['desk'], {'desk': '42'});
    });

    testWidgets('asks before unsealing, and keeps the old seal in the history', (tester) async {
      final container = await open(
        tester,
        record: guardRecordJson({
          'selected': ['bag-1'],
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'tagNumber': '0220123456',
              'photos': [photoJson('p1')],
            },
          ],
          'seals': [
            {'version': 1, 'sealedAt': '2026-10-13T08:12:00Z', 'manifest': '{}', 'sha256': 'cd' * 32, 'sharedAt': '2026-10-13T08:13:00Z'},
          ],
        }),
      );

      expect(find.text('Sealed'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Make changes?'), findsOneWidget);
      await tapOn(tester, find.descendant(of: find.byType(BottomSheet), matching: find.text('Make changes')));

      // A seal made at the desk goes back to the desk.
      expect(find.text('At the check-in desk'), findsOneWidget);
      final seals = container.read(guardStoreProvider).getGuardRecord('trip-1').seals;
      expect(seals, hasLength(1));
      expect(seals.single.version, 1);
      expect(seals.single.supersededAt, isNotNull);
    });

    testWidgets("asks when the phone doesn't say whether it went, and turns the landing reminder on", (tester) async {
      final container = await open(
        tester,
        settings: {
          'contact': {'name': 'Sam Lee'},
        },
        record: guardRecordJson({
          'selected': ['bag-1'],
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'tagNumber': '0220123456',
              'photos': [photoJson('p1')],
            },
          ],
          'seals': [
            {'version': 1, 'sealedAt': '2026-10-13T08:12:00Z', 'manifest': '{}', 'sha256': 'cd' * 32},
          ],
          'events': sealedChain(),
        }),
      );
      Seal seal() => currentSeal(container.read(guardStoreProvider).getGuardRecord('trip-1'))!;

      // Sealed but not sent, so it picks up at the send step.
      expect(find.text('Send it before you leave the desk'), findsOneWidget);
      expect(find.text('Sam Lee'), findsOneWidget);
      fakes.sharer.result = ShareResult.unknown;
      await tapText(tester, 'Send to Sam');

      // Not yet: the record stays unsent, and says why.
      expect(find.text('Did you send it to Sam Lee?'), findsOneWidget);
      await tapText(tester, 'Not yet');
      expect(seal().sharedAt, isNull);
      expect(find.textContaining("so it isn't marked as sent."), findsOneWidget);

      await tapText(tester, 'Send to Sam');
      await tapText(tester, 'Yes, I sent it');
      expect(seal().sharedAt, isNotNull);
      expect(seal().sentTo, 'Sam Lee');
      expect(find.textContaining("so it isn't marked as sent."), findsNothing);

      await tapText(tester, 'Remind me to check my tags when I land');
      expect(container.read(guardSettingsProvider).reminders, isTrue);
    });
  });
}
