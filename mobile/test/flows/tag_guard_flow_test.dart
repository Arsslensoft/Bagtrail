import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/features/tag_guard/guard_photos.dart';
import 'package:bagtrail/router.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart' show KeyPairType, Signature, SimplePublicKey;
import 'package:cryptography/dart.dart' show DartEd25519;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../fakes/fake_camera.dart';
import '../fakes/fake_scanner.dart';
import '../features/tag_guard/guard_test_kit.dart';
import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

/// Tag guard from end to end, through the app's own router: sealed and signed
/// on the phone, and sent as a file.
void main() {
  late GuardFakes fakes;
  late FakeCamera camera;
  late FakeScanner scanner;
  late AppStorage storage;

  setUp(() {
    fakes = GuardFakes(position: airportPosition);
    camera = FakeCamera();
    scanner = FakeScanner();
    storage = guardStorage(
      trips: [
        makeTrip(
          change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'JNB', toAirportCode: 'FRA'),
        ),
      ],
      luggages: [
        makeLuggage(id: 'bag-1', name: 'Big suitcase', products: [makeProduct()]),
        makeLuggage(id: 'bag-2', name: 'Duffel'),
      ],
    );
  });

  Future<GoRouter> start(WidgetTester tester, String location) async {
    usePhoneSize(tester);
    final (_, router) = await pumpApp(
      tester,
      location: location,
      storage: storage,
      overrides: [...fakes.overrides, camera.asOverride, ...scanner.overrides],
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> shutter(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Take photo'));
    await tester.pumpAndSettle();
  }

  Finder photo(String alt) => find.byWidgetPredicate((widget) => widget is PhotoThumb && widget.alt == alt);

  testWidgets('records two bags at home, then the desk with no camera, seals and hands over a record anyone can check', (tester) async {
    await start(tester, Routes.trip('trip-1'));
    await tapText(tester, 'Tag guard');
    await tapText(tester, 'Start at home');

    // 1. Both bags, at home.
    await tapText(tester, 'Big suitcase');
    await tapText(tester, 'Duffel');
    await tapText(tester, 'Next: photos of 2 bags');

    // 2. One camera session walks through each bag open, its seal and the whole bag.
    await tapText(tester, 'Open the camera');
    for (final bag in ['Big suitcase', 'Duffel']) {
      for (final shot in ['Packed', 'Seal', 'Bag']) {
        expect(find.text('$bag · $shot'), findsOneWidget);
        await shutter(tester);
      }
    }
    expect(photo('Big suitcase: bag photo'), findsOneWidget);
    expect(photo('Duffel: packed photo'), findsOneWidget);
    await tapText(tester, 'Next: details');

    // 3. A weight on the home scale and a numbered zip tie.
    await tester.enterText(fieldLabelled('Weight of Big suitcase in kilograms'), '23.4');
    await tapOn(tester, find.text('Zip tie').first);
    await tester.enterText(fieldLabelled('Seal number on Big suitcase'), 'A123');
    await tapText(tester, 'Next: seal at home');

    // 4. Sealed at home, and signed on the phone at once.
    await tapText(tester, 'Seal and sign');
    expect(find.text('Sealed'), findsOneWidget);
    expect(find.textContaining('Signed on your phone · key '), findsOneWidget);
    await tapText(tester, 'Next: at the desk');

    // 5. At the desk the phone's position is found on its own. The stubs come at the end.
    expect(find.text('Location found: the record will show where it was made.'), findsOneWidget);
    await tester.enterText(fieldLabelled('Check-in desk number'), '42');
    await tester.enterText(fieldLabelled('Weight of Big suitcase on the desk scale'), '23.6');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tapText(tester, 'Scan a claim stub');
    await scanner.emitScan(tester, '0220123456', format: ScanFormat.itf);
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('No stub yet').first);
    await tapText(tester, 'Scan a claim stub');
    await scanner.emitScan(tester, '0220654321', format: ScanFormat.itf);
    await tester.pumpAndSettle();
    expect(find.text('0 220 654321 added to Duffel.'), findsOneWidget);
    await tapText(tester, 'Next: seal');
    await tapText(tester, 'Seal and sign');
    expect(find.text('Sealed'), findsOneWidget);
    await tapText(tester, 'Next: send it');

    // 6. The contact is set once; the record goes out as a file.
    await tapText(tester, 'Add');
    await tester.enterText(fieldLabelled('Their name'), 'Maria Silva');
    await tapText(tester, 'Save contact');
    await tapText(tester, 'Send to Maria');
    final shared = fakes.sharer.shared.single;
    expect(shared.file.fileName, matches(RegExp(r'^Bag_record_Summer_in_Lisbon_\d{4}-\d{2}-\d{2}\.html$')));
    expect(find.text('Did it go to Maria Silva?'), findsOneWidget);
    await tapText(tester, 'Yes');
    expect(find.textContaining('A copy went to Maria Silva.'), findsOneWidget);

    // Check the record the way its reader would, with a SHA-256 tool and one that checks Ed25519.
    final html = utf8.decode(shared.file.bytes);
    // The trip lands in Frankfurt, so the labels carry German too.
    expect(html, contains('<span class="tr">· '));
    final fingerprint = RegExp(r'<div class="seal">.*?: ([0-9a-f]{64})</div>').firstMatch(html)![1];
    final manifest = base64Decode(RegExp(r'<h3>record\.b64</h3>\n<pre>([A-Za-z0-9+/=]+)</pre>').firstMatch(html)![1]!);
    expect(crypto.sha256.convert(manifest).toString(), fingerprint);
    String file(String name) => RegExp('<h3>${RegExp.escape(name)}</h3>\\n<pre>([^<]+)</pre>').firstMatch(html)![1]!;
    final key = base64Decode(file('key.pem').split('\n').where((line) => !line.startsWith('-----')).join());
    final signature = Signature(
      base64Decode(file('signature.b64')),
      publicKey: SimplePublicKey(key.sublist(key.length - 32), type: KeyPairType.ed25519),
    );
    final signed = await tester.runAsync(() => DartEd25519().verify(crypto.sha256.convert(manifest).bytes, signature: signature));
    expect(signed, isTrue);

    final sealed = jsonDecode(utf8.decode(manifest)) as Map<String, Object?>;
    expect(sealed['v'], 2);
    expect(sealed['version'], 2);
    expect((sealed['previous']! as Map)['version'], 1);
    final desk = sealed['desk']! as Map<String, Object?>;
    expect(desk['desk'], '42');
    expect(desk['location'], allOf(containsPair('lat', -26.1392), containsPair('lon', 28.246)));
    final bags = (sealed['bags']! as List).cast<Map<String, Object?>>();
    expect([for (final bag in bags) bag['name']], ['Big suitcase', 'Duffel']);
    expect(bags[0], allOf(containsPair('tagNumber', '0220123456'), containsPair('tagFrom', 'scan')));
    expect(bags[0], allOf(containsPair('weightKg', 23.6), containsPair('weightFrom', 'typed'), containsPair('homeWeightKg', 23.4)));
    expect(bags[0]['closure'], {'kind': 'zip-tie', 'number': 'A123'});
    expect(bags[1], allOf(containsPair('tagNumber', '0220654321'), containsPair('tagFrom', 'scan')));
    final photos = (bags[0]['photos']! as List).cast<Map<String, Object?>>();
    expect([for (final p in photos) (p['kind'], p['source'])], [('packed', 'camera'), ('closure', 'camera'), ('bag', 'camera')]);
    // Taken at home: no photo says where.
    expect(photos.every((p) => !p.containsKey('location')), isTrue);
    // Each photo's fingerprint is the SHA-256 of exactly the JPEG the report carries.
    final jpeg = base64Decode(RegExp(r'<img src="data:image/jpeg;base64,([^"]+)"').firstMatch(html)![1]!);
    expect(crypto.sha256.convert(jpeg).toString(), photos[0]['sha256']);

    // The record survives a restart, and the hub shows where it stands.
    await tapText(tester, 'Done');
    await start(tester, Routes.guard('trip-1'));
    expect(find.textContaining(RegExp('^Sealed ')), findsOneWidget);
    await reveal(tester, find.text('Maria Silva'));
    expect(find.text('Maria Silva'), findsOneWidget);
    // Closes the app while the test can still let its providers wind down:
    // with no screen left, they are disposed on a timer.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('checks a bag at the carousel against its check-in photos', (tester) async {
    final router = await start(tester, Routes.checkIn('trip-1'));
    await tapText(tester, 'Big suitcase');
    await tapText(tester, 'Next: photos of 1 bag');
    await tapOn(tester, find.bySemanticsLabel('Take the bag shot'));
    expect(find.text('Big suitcase · Bag'), findsOneWidget);
    await shutter(tester);
    await tapText(tester, 'Next: details');
    await tapText(tester, 'Next: seal at home');
    await tapText(tester, 'Skip');
    await tester.enterText(fieldLabelled('Tag number for Big suitcase'), '0220123456');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tapText(tester, 'Next: seal');
    await tapText(tester, 'Seal and sign');
    expect(find.text('Sealed'), findsOneWidget);

    router.go(Routes.arrival('trip-1'));
    await tester.pumpAndSettle();
    await tapText(tester, "Scan a bag's tag");
    await scanner.emitScan(tester, '0220123456', format: ScanFormat.itf);
    await tester.pumpAndSettle();
    expect(find.text('This is the tag for Big suitcase'), findsOneWidget);
    expect(photo('Big suitcase as recorded'), findsOneWidget);
    await tapText(tester, "Yes, it's mine");
    await tester.enterText(fieldLabelled('Weight now in kilograms'), '23.6');
    await tapText(tester, 'Collected');
    expect(find.text('Big suitcase collected'), findsOneWidget);
    expect(find.textContaining('All your bags are here.'), findsOneWidget);
  });
}
