import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/tag_guard/arrival_wizard.dart';
import 'package:bagtrail/features/tag_guard/cctv_sheet.dart';
import 'package:bagtrail/features/tag_guard/check_in_wizard.dart';
import 'package:bagtrail/features/tag_guard/history_sheet.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/photo_store.dart';
import 'package:bagtrail/features/tag_guard/statement_card.dart';
import 'package:bagtrail/features/tag_guard/tag_guard_card.dart';
import 'package:bagtrail/features/tag_guard/tag_guard_page.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../fakes/fake_camera.dart';
import '../fakes/fake_scanner.dart';
import '../features/tag_guard/guard_test_kit.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Tag guard's page, its wizards and sheets, in both schemes:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/tag_guard_test.dart
void main() {
  setUpAll(loadAppFonts);

  final trip = makeTrip(
    name: 'Frankfurt book fair',
    color: '#7CC4FF',
    change: (t) =>
        t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'IST', toAirportCode: 'FRA', departureAt: '2026-10-15T17:40:00.000Z'),
  );
  final luggages = [
    makeLuggage(
      id: 'bag-1',
      name: 'Big suitcase',
      color: '#7CC4FF',
      products: [
        makeProduct(),
        makeProduct(id: 'p2', name: 'Camera'),
      ],
    ),
    makeLuggage(
      id: 'bag-2',
      name: 'Duffel',
      color: '#FFB547',
      products: [makeProduct(id: 'p3', name: 'Boots')],
    ),
  ];
  const sha = 'a3f29c1d77e012ab5c8e44d1f09b2a6c3e7d18f45b902c6e1a7d3f8b0c4e9d21';
  const contact = {'name': 'Maria Silva'};

  JsonMap photo(String id, String kind) => {
    'id': id,
    'kind': kind,
    'takenAt': '2026-10-15T15:42:10.000Z',
    'sha256': 'ab' * 32,
    'source': 'camera',
  };
  JsonMap bag(String id, {String? tag, num? kg, List<JsonMap> photos = const [], JsonMap? closure, String? marks, bool video = false}) =>
      compactJson({
        'luggageId': id,
        'checked': true,
        'tagNumber': tag,
        'tagFrom': tag == null ? null : 'photo',
        'weightKg': kg,
        'weightFrom': kg == null ? null : 'photo',
        'marks': marks,
        'closure': closure,
        'photos': photos,
        'videos': video
            ? [
                {
                  'id': 'v1',
                  'takenAt': '2026-10-15T15:43:00.000Z',
                  'sha256': 'ee' * 32,
                  'mimeType': 'video/mp4',
                  'durationS': 14.2,
                  'bytes': 10,
                  'source': 'camera',
                },
              ]
            : null,
      });

  /// Both bags recorded at home: open, sealed and whole, with no tag numbers yet.
  final homeBags = [
    bag(
      'bag-1',
      photos: [photo('p-packed', 'packed'), photo('p-seal', 'closure'), photo('p-bag', 'bag')],
      closure: {'kind': 'zip-tie', 'number': 'A123'},
      marks: 'Navy Samsonite, yellow ribbon on the handle',
    ),
    bag('bag-2', photos: [photo('p-duffel', 'bag')]),
  ];
  final fullBags = [
    bag(
      'bag-1',
      tag: '0220123456',
      kg: 23.4,
      photos: [photo('p-bag', 'bag'), photo('p-scale', 'scale'), photo('p-tag', 'tag')],
      closure: {'kind': 'zip-tie', 'number': 'A123'},
      marks: 'Navy Samsonite, yellow ribbon on the handle',
      video: true,
    ),
    bag('bag-2', tag: '0220654321', kg: 17.8, photos: [photo('p-duffel', 'bag')]),
  ];
  JsonMap sealedRecord({bool shared = true, List<JsonMap>? arrivals}) => guardRecordJson({
    'selected': ['bag-1', 'bag-2'],
    'desk': {'desk': '42'},
    'bags': fullBags,
    'seals': [
      compactJson({
        'version': 1,
        'sealedAt': '2026-10-15T15:46:00.000Z',
        'manifest': '{}',
        'sha256': sha,
        'phoneSignature': phoneSignature.toJson(),
        'sharedAt': shared ? '2026-10-15T15:47:12.000Z' : null,
      }),
    ],
    'arrivals': ?arrivals,
    'events': sealedChain(),
    'updatedAt': '2026-10-15T15:47:12.000Z',
  });

  /// The trip, its bags, [record] and [settings], with the record's photos in the photo store.
  Future<AppStorage> seeded({JsonMap? record, JsonMap settings = const {}}) async {
    final storage = guardStorage(trips: [trip], luggages: luggages, record: record, settings: settings);
    await _savePhotos(GuardPhotoStore(storage.guardPhotos), {
      'p-bag': _suitcasePhoto(navy: true),
      'p-scale': _scalePhoto(),
      'p-tag': _tagPhoto(),
      'p-duffel': _suitcasePhoto(navy: false),
      'p-packed': _suitcasePhoto(navy: true),
      'p-seal': _tagPhoto(),
    });
    return storage;
  }

  Future<ProviderContainer> shoot(
    WidgetTester tester,
    Widget screen, {
    required Brightness brightness,
    JsonMap? record,
    JsonMap settings = const {},
    double textScale = 1,
  }) async {
    usePhoneScreen(tester);
    if (textScale != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final fakes = _fakes();
    final storage = await seeded(record: record, settings: settings);
    final container = await pumpScreen(
      tester,
      screen,
      storage: storage,
      brightness: brightness,
      now: DateTime.utc(2026, 10, 15, 15, 50),
      reducedMotion: false,
      overrides: [...fakes.overrides, FakeCamera().asOverride, ...FakeScanner(animated: true).overrides],
    );
    await settleForScreenshot(tester);
    return container;
  }

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('tag guard intro, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(tester, const TagGuardPage(tripId: 'trip-1'), brightness: brightness);
      await takeScreenshot(tester, 'tag_guard_intro_$scheme');
    });

    testWidgets('tag guard sealed and sent, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const TagGuardPage(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
        settings: {'contact': contact},
      );
      await takeScreenshot(tester, 'tag_guard_sealed_$scheme');
    });

    testWidgets('tag guard card, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.fromLTRB(20, 120, 20, 0),
            child: Column(children: [TagGuardCard(tripId: 'trip-1')]),
          ),
        ),
        brightness: brightness,
        record: sealedRecord(shared: false),
      );
      await takeScreenshot(tester, 'tag_guard_card_$scheme');
    });

    testWidgets('check-in bags, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(tester, const CheckInWizard(tripId: 'trip-1'), brightness: brightness);
      await tester.tap(find.text('Big suitcase'));
      await tester.pump(const Duration(seconds: 1));
      await takeScreenshot(tester, 'check_in_bags_$scheme');
    });

    testWidgets('check-in photos, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [homeBags[0], bag('bag-2')],
        }),
      );
      await takeScreenshot(tester, 'check_in_photos_$scheme');
    });

    testWidgets('check-in camera, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [
            bag('bag-1', photos: [photo('p-bag', 'bag')]),
            bag('bag-2'),
          ],
        }),
      );
      await tester.tap(find.text('Open the camera'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'check_in_camera_$scheme');
    });

    testWidgets('check-in details, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [homeBags[0], bag('bag-2')],
        }),
      );
      await tester.tap(find.text('Next: details'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'check_in_details_$scheme');
    });

    testWidgets('check-in seal at home, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': homeBags,
        }),
      );
      await takeScreenshot(tester, 'check_in_home_seal_$scheme');
    });

    testWidgets('check-in desk, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [
            fullBags[0],
            bag('bag-2', photos: [photo('p-duffel', 'bag')]),
          ],
        }),
      );
      await takeScreenshot(tester, 'check_in_desk_$scheme');
    });

    testWidgets('check-in before the seal, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'bags': [
            fullBags[0],
            bag('bag-2', photos: [photo('p-duffel', 'bag')]),
          ],
        }),
      );
      await tester.tap(find.text('Seal now, add stubs later'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'check_in_seal_$scheme');
    });

    testWidgets('check-in sealed, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
        settings: {'contact': contact},
      );
      await takeScreenshot(tester, 'check_in_sealed_$scheme');
    });

    testWidgets('check-in sent, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
        settings: {'contact': contact},
      );
      await tester.tap(find.text('Next: send it'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'check_in_sent_$scheme');
    });

    testWidgets('check-in send, no contact yet, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CheckInWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(shared: false),
      );
      await takeScreenshot(tester, 'check_in_contact_$scheme');
    });

    testWidgets('arrival list, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const ArrivalWizard(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(
          arrivals: [
            {'at': '2026-10-16T06:10:00.000Z', 'outcome': 'match', 'luggageId': 'bag-2', 'scannedTag': '0220654321'},
          ],
        ),
      );
      await takeScreenshot(tester, 'arrival_list_$scheme');
    });

    testWidgets('arrival compare, $scheme', skip: !screenshotsEnabled, (tester) async {
      final scanner = FakeScanner(animated: true);
      usePhoneScreen(tester);
      final fakes = _fakes();
      await pumpScreen(
        tester,
        const ArrivalWizard(tripId: 'trip-1'),
        storage: await seeded(record: sealedRecord()),
        brightness: brightness,
        now: DateTime.utc(2026, 10, 16, 6),
        reducedMotion: false,
        overrides: [...fakes.overrides, FakeCamera().asOverride, ...scanner.overrides],
      );
      await settleForScreenshot(tester);
      await tester.tap(find.text("Scan a bag's tag"));
      await tester.pump(const Duration(seconds: 1));
      await scanner.emitScan(tester, '0220123456');
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'arrival_compare_$scheme');

      await tester.tap(find.text("Yes, it's mine"));
      await settleForScreenshot(tester);
      await tester.tap(find.text('Broken'));
      await tester.enterText(fieldLabelled('Weight now in kilograms'), '26.1');
      FocusManager.instance.primaryFocus?.unfocus();
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'arrival_check_$scheme');

      await tester.tap(find.text('Report it'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'arrival_report_$scheme');
    });

    testWidgets('arrival collected, $scheme', skip: !screenshotsEnabled, (tester) async {
      final scanner = FakeScanner(animated: true);
      usePhoneScreen(tester);
      final fakes = _fakes();
      await pumpScreen(
        tester,
        const ArrivalWizard(tripId: 'trip-1'),
        storage: await seeded(
          record: sealedRecord(
            arrivals: [
              {'at': '2026-10-16T06:10:00.000Z', 'outcome': 'match', 'luggageId': 'bag-2', 'scannedTag': '0220654321'},
            ],
          ),
        ),
        brightness: brightness,
        now: DateTime.utc(2026, 10, 16, 6),
        reducedMotion: false,
        overrides: [...fakes.overrides, FakeCamera().asOverride, ...scanner.overrides],
      );
      await settleForScreenshot(tester);
      await tester.tap(find.text("Scan a bag's tag"));
      await tester.pump(const Duration(seconds: 1));
      await scanner.emitScan(tester, '0220123456');
      await settleForScreenshot(tester);
      await tester.tap(find.text("Yes, it's mine"));
      await settleForScreenshot(tester);
      await tester.tap(find.text('Collected'));
      await tester.pump(const Duration(milliseconds: 500));
      await takeScreenshot(tester, 'arrival_collected_$scheme');
    });

    testWidgets('history, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const HistorySheet(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
      );
      await takeScreenshot(tester, 'history_$scheme');
    });

    testWidgets('cctv letter, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const CctvSheet(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
      );
      await takeScreenshot(tester, 'cctv_$scheme');
    });

    testWidgets('contact sheet, $scheme', skip: !screenshotsEnabled, (tester) async {
      await shoot(
        tester,
        const TagGuardPage(tripId: 'trip-1'),
        brightness: brightness,
        record: sealedRecord(),
      );
      await tester.scrollUntilVisible(find.text('Trusted contact'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Trusted contact'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'contact_$scheme');
    });
  }

  testWidgets('check-in sealing', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const CheckInWizard(tripId: 'trip-1'),
      brightness: Brightness.dark,
      record: guardRecordJson({
        'selected': ['bag-1', 'bag-2'],
        'bags': [
          fullBags[0],
          bag('bag-2', photos: [photo('p-duffel', 'bag')]),
        ],
      }),
    );
    await tester.tap(find.text('Seal now, add stubs later'));
    await settleForScreenshot(tester);
    await tester.tap(find.text('Seal and sign'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/check_in_sealing.png'));
    // The ring closes at 900 ms and the confetti flies from it.
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump(const Duration(milliseconds: 260));
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/check_in_sealed_confetti.png'));
    await takeScreenshot(tester, 'check_in_sealing_done');
  });

  testWidgets('check-in seal warnings', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const CheckInWizard(tripId: 'trip-1'),
      brightness: Brightness.light,
      record: guardRecordJson({
        'selected': ['bag-1', 'bag-2'],
        'bags': [fullBags[0], bag('bag-2')],
      }),
    );
    await tester.tap(find.text('Seal now, add stubs later'));
    await tester.pump(const Duration(seconds: 1));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await takeScreenshot(tester, 'check_in_seal_warnings');
  });

  testWidgets('check-in without bags', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      const CheckInWizard(tripId: 'trip-1'),
      storage: guardStorage(trips: [trip], luggages: const []),
      reducedMotion: false,
      overrides: _fakes().overrides,
    );
    await takeScreenshot(tester, 'check_in_no_bags');
  });

  testWidgets('arrival with nothing to check', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const ArrivalWizard(tripId: 'trip-1'),
      brightness: Brightness.light,
      record: guardRecordJson(),
    );
    await takeScreenshot(tester, 'arrival_empty');
  });

  testWidgets('statement card in German', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const StatementCard(tripId: 'trip-1', lang: Lang.de),
      brightness: Brightness.dark,
      record: sealedRecord(),
      settings: {'contact': contact},
    );
    await takeScreenshot(tester, 'statement_de');
  });

  testWidgets('statement card in Arabic', skip: !screenshotsEnabled, (tester) async {
    await loadArabicFont();
    await shoot(
      tester,
      // Phones draw Arabic in their own system font; the test has none, so it borrows the PDFs'.
      Builder(
        builder: (context) => Theme(
          data: Theme.of(context).copyWith(textTheme: Theme.of(context).textTheme.apply(fontFamilyFallback: const ['NotoSansArabic'])),
          child: const StatementCard(tripId: 'trip-1', lang: Lang.ar),
        ),
      ),
      brightness: Brightness.dark,
      record: sealedRecord(),
      settings: {'contact': contact},
    );
    await takeScreenshot(tester, 'statement_ar');
  });

  testWidgets('tag guard sealed, large text', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const TagGuardPage(tripId: 'trip-1'),
      brightness: Brightness.dark,
      record: sealedRecord(),
      settings: {'contact': contact},
      textScale: 1.3,
    );
    await takeScreenshot(tester, 'tag_guard_sealed_large');
  });

  testWidgets('check-in photos, large text', skip: !screenshotsEnabled, (tester) async {
    await shoot(
      tester,
      const CheckInWizard(tripId: 'trip-1'),
      brightness: Brightness.light,
      record: guardRecordJson({
        'selected': ['bag-1', 'bag-2'],
        'bags': [fullBags[0], bag('bag-2')],
      }),
      textScale: 1.3,
    );
    await takeScreenshot(tester, 'check_in_photos_large');
  });
}

/// Istanbul airport, where the bags are checked in.
GuardFakes _fakes() {
  final fakes = GuardFakes(
    position: (latitude: 41.2753, longitude: 28.7519, accuracy: 18.0, timestamp: DateTime.utc(2026, 10, 15, 15, 41)),
  );
  fakes.airports = AirportTable.parse('IST|TR|41.2753|28.7519|Istanbul|Istanbul Airport\n');
  return fakes;
}

Future<void> _savePhotos(GuardPhotoStore store, Map<String, Uint8List> photos) async {
  for (final MapEntry(:key, :value) in photos.entries) {
    await store.savePhoto(key, value);
  }
}

/// The Arabic text face the PDFs use, so the card's Arabic shows as letters, not boxes.
Future<void> loadArabicFont() async {
  final loader = FontLoader('NotoSansArabic')..addFont(rootBundle.load('assets/pdf_fonts/NotoSansArabic-Regular.ttf'));
  await loader.load();
}

img.Color _rgb(int hex) => img.ColorRgb8((hex >> 16) & 0xff, (hex >> 8) & 0xff, hex & 0xff);

/// A floor, lit from above, under whatever is drawn on it.
img.Image _floor(int top, int bottom) {
  final image = img.Image(width: 320, height: 320);
  for (var y = 0; y < 320; y++) {
    final t = y / 320;
    int mix(int a, int b) => (a + (b - a) * t).round();
    final color = img.ColorRgb8(
      mix((top >> 16) & 0xff, (bottom >> 16) & 0xff),
      mix((top >> 8) & 0xff, (bottom >> 8) & 0xff),
      mix(top & 0xff, bottom & 0xff),
    );
    img.drawLine(image, x1: 0, y1: y, x2: 319, y2: y, color: color);
  }
  return image;
}

/// A suitcase standing on the check-in belt: navy with a yellow ribbon, or an amber duffel.
Uint8List _suitcasePhoto({required bool navy}) {
  final image = _floor(0x8E8A84, 0x4A4744);
  // The belt.
  img.fillRect(image, x1: 0, y1: 238, x2: 319, y2: 319, color: _rgb(0x2B2A2A));
  for (var x = 0; x < 320; x += 26) {
    img.drawLine(image, x1: x, y1: 238, x2: x + 18, y2: 319, color: _rgb(0x3A3938), thickness: 3);
  }
  if (navy) {
    img.fillRect(image, x1: 92, y1: 52, x2: 132, y2: 70, color: _rgb(0x1C1F26), radius: 6);
    img.fillRect(image, x1: 70, y1: 66, x2: 250, y2: 262, color: _rgb(0x24375E), radius: 18);
    for (final x in [100, 130, 160, 190, 220]) {
      img.drawLine(image, x1: x, y1: 74, x2: x, y2: 254, color: _rgb(0x30477A), thickness: 4);
    }
    img.fillRect(image, x1: 138, y1: 40, x2: 182, y2: 70, color: _rgb(0x15171C), radius: 8);
    img.fillRect(image, x1: 148, y1: 46, x2: 172, y2: 60, color: _rgb(0x8E8A84), radius: 4);
    // A yellow ribbon on the handle.
    img.fillRect(image, x1: 176, y1: 50, x2: 190, y2: 96, color: _rgb(0xF5C518), radius: 3);
    img.fillRect(image, x1: 84, y1: 262, x2: 104, y2: 276, color: _rgb(0x111111), radius: 6);
    img.fillRect(image, x1: 216, y1: 262, x2: 236, y2: 276, color: _rgb(0x111111), radius: 6);
  } else {
    img.fillRect(image, x1: 48, y1: 130, x2: 272, y2: 262, color: _rgb(0xC77E1E), radius: 46);
    img.fillRect(image, x1: 58, y1: 150, x2: 262, y2: 160, color: _rgb(0x8A5512), radius: 4);
    img.drawCircle(image, x: 160, y: 132, radius: 46, color: _rgb(0x5C3A0E));
    img.drawCircle(image, x: 160, y: 132, radius: 45, color: _rgb(0x5C3A0E));
    img.fillRect(image, x1: 100, y1: 190, x2: 220, y2: 236, color: _rgb(0xB06D17), radius: 10);
  }
  return img.encodeJpg(image, quality: 80);
}

/// The desk scale's display, reading 23.4.
Uint8List _scalePhoto() {
  final image = _floor(0x6E6A66, 0x3C3936);
  img.fillRect(image, x1: 40, y1: 90, x2: 280, y2: 230, color: _rgb(0x1D1F22), radius: 16);
  img.fillRect(image, x1: 62, y1: 112, x2: 258, y2: 208, color: _rgb(0x0E2A1C), radius: 8);
  img.drawString(image, '23.4', font: img.arial48, x: 104, y: 132, color: _rgb(0x5CF2A0));
  img.drawString(image, 'kg', font: img.arial24, x: 214, y: 164, color: _rgb(0x5CF2A0));
  return img.encodeJpg(image, quality: 80);
}

/// The airline tag on the handle, its barcode and number readable.
Uint8List _tagPhoto() {
  final image = _floor(0x24375E, 0x1A2744);
  img.fillRect(image, x1: 70, y1: 30, x2: 250, y2: 300, color: _rgb(0xF4F1EA), radius: 10);
  var x = 92;
  var i = 0;
  while (x < 228) {
    final w = [2, 4, 2, 6, 2, 3][i % 6];
    img.fillRect(image, x1: x, y1: 70, x2: x + w, y2: 180, color: _rgb(0x161616));
    x += w + [3, 2, 4, 2, 3, 2][i % 6];
    i++;
  }
  img.drawString(image, 'LH 220123456', font: img.arial24, x: 86, y: 196, color: _rgb(0x161616));
  img.drawString(image, 'FRA', font: img.arial48, x: 118, y: 232, color: _rgb(0x161616));
  return img.encodeJpg(image, quality: 82);
}
