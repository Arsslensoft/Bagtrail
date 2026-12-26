import 'dart:convert';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/scan/barcode_scanner.dart';
import 'package:bagtrail/features/trips/next_trip_card.dart';
import 'package:bagtrail/features/trips/trip_detail_page.dart';
import 'package:bagtrail/features/trips/trip_sheet.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_media_picker.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'helpers.dart';

void main() {
  late FakeSharer sharer;
  late FakeMediaPicker picker;
  late FakeScanner scanner;

  setUp(() {
    sharer = FakeSharer();
    picker = FakeMediaPicker();
    scanner = FakeScanner();
  });

  Future<TripsRepository> open(WidgetTester tester, {AppStorage? storage, String? phone}) async {
    final (container, _) = await pumpApp(
      tester,
      storage: storage ?? seededStorage(),
      overrides: [sharer.asOverride, picker.asOverride, ...scanner.overrides, if (phone != null) phoneIn(phone)],
    );
    await tester.pumpAndSettle();
    return container.read(tripsRepositoryProvider);
  }

  group('trips page', () {
    testWidgets('shows an empty state with no way back', (tester) async {
      useTallPhone(tester);
      await open(tester);

      expect(find.text('Trips'), findsWidgets);
      expect(find.text('No trips yet'), findsOneWidget);
      expect(find.byTooltip('Go back'), findsNothing);
    });

    testWidgets('creates a trip and keeps it in storage', (tester) async {
      useTallPhone(tester);
      final (container, _) = await pumpApp(tester, storage: seededStorage());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create trip'));
      await tester.pumpAndSettle();
      await tester.enterText(fieldOf('Trip name'), 'Summer in Lisbon');
      await tester.enterText(fieldOf('From'), 'LHR');
      await tester.enterText(fieldOf('To'), 'LIS');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(find.text('Summer in Lisbon'), findsOneWidget);
      expect(find.textContaining('LHR → LIS', findRichText: true), findsOneWidget);
      expect(find.text('0 bags'), findsOneWidget);
      final trips = container.read(tripsRepositoryProvider).trips();
      expect(trips, hasLength(1));
      expect((trips.single.name, trips.single.fromAirportCode, trips.single.toAirportCode), ('Summer in Lisbon', 'LHR', 'LIS'));
      expect(jsonDecode(container.read(appStorageProvider).records.get(StorageKeys.trips)!) as List<Object?>, hasLength(1));
    });

    testWidgets('counts the bags of each trip', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [makeTrip(id: 'a', name: 'Tokyo')],
          luggages: [
            makeLuggage(id: '1', tripId: 'a'),
            makeLuggage(id: '2', tripId: 'a'),
          ],
        ),
      );

      expect(find.text('2 bags'), findsOneWidget);
    });

    testWidgets('filters trips by name or description', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            makeTrip(id: 'a', name: 'Tokyo'),
            makeTrip(
              id: 'b',
              name: 'Lisbon',
              change: (t) => t.copyWith(description: 'Portugal with friends'),
            ),
          ],
        ),
      );
      await tester.tap(find.byTooltip('Search trips'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search trips...');

      await tester.enterText(search, 'PORTUGAL');
      await tester.pumpAndSettle();
      expect(find.text('Lisbon'), findsOneWidget);
      expect(find.text('Tokyo'), findsNothing);

      await tester.enterText(search, 'Rome');
      await tester.pumpAndSettle();
      expect(find.text('No trips match your search.'), findsOneWidget);

      // Closing the search shows every trip again.
      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(find.text('Tokyo'), findsOneWidget);
      expect(find.text('Lisbon'), findsOneWidget);
    });

    testWidgets('opens a trip and comes back', (tester) async {
      useTallPhone(tester);
      final (_, router) = await pumpApp(
        tester,
        storage: seededStorage(
          trips: [makeTrip(id: 'trip-1', name: 'Tokyo')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tokyo'));
      await tester.pumpAndSettle();

      expect(find.byType(TripDetailPage), findsOneWidget);
      expect(find.text('Tokyo'), findsOneWidget);
      expect(locationOf(router), '/trips/trip-1');

      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();

      expect(find.byType(TripDetailPage), findsNothing);
      expect(find.text('Trips'), findsWidgets);
    });

    testWidgets('edits a trip from its row', (tester) async {
      useTallPhone(tester);
      final trips = await open(
        tester,
        storage: seededStorage(
          trips: [makeTrip(id: 'trip-1', name: 'Tokyo')],
        ),
      );

      await tapRowAction(tester, 'Tokyo', 'Edit');
      expect(find.text('Edit trip'), findsOneWidget);
      await tester.enterText(fieldOf('Trip name'), 'Tokyo & Kyoto');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Tokyo & Kyoto'), findsOneWidget);
      expect(trips.trips().single.name, 'Tokyo & Kyoto');
    });

    testWidgets('deletes a trip and its bags after confirmation', (tester) async {
      useTallPhone(tester);
      final trips = await open(
        tester,
        storage: seededStorage(
          trips: [
            makeTrip(id: 'a', name: 'Tokyo'),
            makeTrip(id: 'b', name: 'Lisbon'),
          ],
          luggages: [
            makeLuggage(id: 'a-1', tripId: 'a'),
            makeLuggage(id: 'b-1', tripId: 'b'),
          ],
        ),
      );

      await tapRowAction(tester, 'Tokyo', 'Delete');
      expect(find.text('Delete trip?'), findsOneWidget);
      expect(find.text('Delete Tokyo and all its bags and products? This cannot be undone.'), findsOneWidget);
      await tester.tap(inSheet('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Tokyo'), findsNothing);
      expect(find.text('Lisbon'), findsOneWidget);
      expect(trips.trips().map((t) => t.id), ['b']);
      expect(trips.luggages().map((l) => l.id), ['b-1']);
    });

    testWidgets('keeps the trip when deletion is cancelled', (tester) async {
      useTallPhone(tester);
      final trips = await open(
        tester,
        storage: seededStorage(trips: [makeTrip(name: 'Tokyo')]),
      );

      await tapRowAction(tester, 'Tokyo', 'Delete');
      await tester.tap(inSheet('Cancel'));
      await tester.pumpAndSettle();

      expect(trips.trips(), hasLength(1));
      expect(find.text('Tokyo'), findsOneWidget);
    });

    testWidgets('shows the next departure as a boarding pass, with a live countdown and the bags', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            makeTrip(
              id: 'next',
              name: 'Lisbon in October',
              change: (t) => t.copyWith(
                fromAirportCode: 'LHR',
                toAirportCode: 'LIS',
                flightNumber: 'TP1351',
                departureAt: '2026-10-17T10:30:00.000Z',
                arrivalAt: '2026-10-17T13:05:00.000Z',
              ),
            ),
            makeTrip(
              id: 'later',
              name: 'Tokyo',
              change: (t) => t.copyWith(departureAt: '2026-12-01T10:00:00.000Z'),
            ),
          ],
          luggages: [
            makeLuggage(tripId: 'next', products: [makeProduct(quantity: 3)]),
          ],
        ),
      );

      final card = find.byType(NextTripCard);
      expect(find.descendant(of: card, matching: find.text('NEXT DEPARTURE')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Lisbon in October')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.bySemanticsLabel('LHR')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('London')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('1 bag · 3 items')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('2 days 02 hours 30 minutes')), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('1 trip'), findsOneWidget);
      expect(find.text('1 upcoming · 1 bag · 3 items'), findsNothing);
      expect(find.text('2 upcoming · 1 bag · 3 items'), findsOneWidget);
    });

    testWidgets("shows the next departure's times and date on its airports' clocks", (tester) async {
      useTallPhone(tester);
      // Leaving Tokyo at 00:30 on 2 November, Tokyo time, which is still the
      // 1st on the phone in Paris.
      await open(
        tester,
        phone: 'Europe/Paris',
        storage: seededStorage(
          trips: [
            makeTrip(
              name: 'Home',
              change: (t) => t.copyWith(
                fromAirportCode: 'NRT',
                toAirportCode: 'CDG',
                flightNumber: 'AF275',
                departureAt: '2026-11-01T15:30:00.000Z',
                departureZone: 'Asia/Tokyo',
                arrivalAt: '2026-11-02T04:30:00.000Z',
                arrivalZone: 'Europe/Paris',
              ),
            ),
          ],
        ),
      );

      final card = find.byType(NextTripCard);
      expect(find.descendant(of: card, matching: find.text('12:30\u202fAM')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('UTC+9')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('05:30\u202fAM')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('AF275 · Mon, Nov 2')), findsOneWidget);
    });

    testWidgets('moves trips that have landed to the past tab', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            makeTrip(
              id: 'done',
              name: 'Rome',
              change: (t) => t.copyWith(departureAt: '2026-09-01T10:00:00.000Z'),
            ),
            makeTrip(
              id: 'soon',
              name: 'Oslo',
              change: (t) => t.copyWith(departureAt: '2026-11-01T10:00:00.000Z'),
            ),
          ],
        ),
      );
      expect(find.text('Oslo'), findsOneWidget);
      expect(find.text('Rome'), findsNothing);

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();

      expect(find.text('Rome'), findsOneWidget);
      expect(find.text('Oslo'), findsNothing);
    });

    testWidgets('says when nothing is planned, and that landed trips move to the past', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            makeTrip(
              name: 'Rome',
              change: (t) => t.copyWith(departureAt: '2026-09-01T10:00:00.000Z'),
            ),
          ],
        ),
      );
      expect(find.text('Nothing planned'), findsOneWidget);

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan a trip'));
      await tester.pumpAndSettle();

      expect(find.byType(TripSheet), findsOneWidget);
    });

    testWidgets('starts a trip from a boarding pass from the dock', (tester) async {
      useTallPhone(tester);
      final trips = await open(
        tester,
        storage: seededStorage(trips: [makeTrip(name: 'Rome')]),
      );

      await tester.tap(find.byTooltip('New trip from a boarding pass'));
      await tester.pumpAndSettle();
      expect(find.byType(ScannerPage), findsOneWidget);

      await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      // Day 226 has gone by this year, so it lands on the past tab.
      expect(trips.trips().map((t) => t.name), ['Rome', 'YUL to FRA']);
    });

    testWidgets('opens settings', (tester) async {
      useTallPhone(tester);
      await open(tester);

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Appearance'), findsOneWidget);
    });

    group('JSON transfer', () {
      testWidgets('shares a trip as a JSON file', (tester) async {
        useTallPhone(tester);
        final trip = makeTrip(id: 'trip-1', name: 'Tokyo & Kyoto');
        final bag = makeLuggage(tripId: 'trip-1', products: [makeProduct()]);
        await open(
          tester,
          storage: seededStorage(trips: [trip], luggages: [bag]),
        );

        await tapRowAction(tester, 'Tokyo & Kyoto', 'Export JSON');

        expect(sharer.saved, hasLength(1));
        final saved = sharer.saved.single;
        expect(saved.fileName, matches(RegExp(r'^Tokyo_Kyoto_\d{4}-\d{2}-\d{2}\.json$')));
        expect(saved.copy.title, 'Trip export: Tokyo & Kyoto');
        expect(saved.copy.text, 'Exported trip data (${saved.fileName})');
        final file = jsonDecode(saved.json) as Map<String, Object?>;
        expect(file['app'], 'lo-trip');
        expect(file['v'], 1);
        expect(file['trip'], trip.toJson());
        expect(file['luggages'], [bag.toJson()]);
        // Indented, as the Capacitor app wrote it.
        expect(saved.json, contains('\n  "app": "lo-trip"'));
      });

      void queueTripFile(String contents) => picker.queueFile('tokyo.json', utf8.encode(contents));

      testWidgets('imports a trip file chosen by the user', (tester) async {
        useTallPhone(tester);
        final trips = await open(tester);
        queueTripFile(
          jsonEncode({
            'app': 'lo-trip',
            'v': 1,
            'exportedAt': '2026-10-01T00:00:00.000Z',
            'trip': makeTrip(name: 'Tokyo').toJson(),
            'luggages': [
              makeLuggage(products: [makeProduct()]).toJson(),
            ],
          }),
        );

        await tester.tap(find.text('Import a trip file'));
        await tester.pumpAndSettle();

        expect(picker.extensions.single, ['json']);
        expect(find.text('Imported trip "Tokyo" from tokyo.json'), findsOneWidget);
        expect(find.text('1 bag'), findsOneWidget);
        expect(trips.trips(), hasLength(1));
        expect(trips.luggages().single.products, hasLength(1));
      });

      testWidgets('imports from the top bar once there are trips', (tester) async {
        useTallPhone(tester);
        final trips = await open(
          tester,
          storage: seededStorage(trips: [makeTrip(name: 'Rome')]),
        );
        queueTripFile(jsonEncode({'app': 'lo-trip', 'v': 1, 'trip': makeTrip(name: 'Tokyo').toJson(), 'luggages': <Object?>[]}));

        await tester.tap(find.byTooltip('Import trip file'));
        await tester.pumpAndSettle();

        expect(trips.trips().map((t) => t.name), ['Rome', 'Tokyo']);
      });

      testWidgets('does nothing when no file is chosen', (tester) async {
        useTallPhone(tester);
        final trips = await open(tester);

        await tester.tap(find.text('Import a trip file'));
        await tester.pumpAndSettle();

        expect(picker.calls, ['pickFile']);
        expect(trips.trips(), isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('reports a file that is not a trip export', (tester) async {
        useTallPhone(tester);
        final trips = await open(tester);
        queueTripFile(jsonEncode({'app': 'lo-bag', 'v': 1, 'luggage': <String, Object?>{}}));

        await tester.tap(find.text('Import a trip file'));
        await tester.pumpAndSettle();

        expect(find.text('Unsupported import file format'), findsOneWidget);
        expect(trips.trips(), isEmpty);
      });

      testWidgets('reports a file that is not JSON', (tester) async {
        useTallPhone(tester);
        final trips = await open(tester);
        queueTripFile('not json at all');

        await tester.tap(find.text('Import a trip file'));
        await tester.pumpAndSettle();

        expect(find.textContaining('JSON'), findsWidgets);
        expect(find.descendant(of: find.byType(SnackBar), matching: find.textContaining('JSON')), findsOneWidget);
        expect(trips.trips(), isEmpty);
      });
    });
  });

  testWidgets('reads each trip card out as one button', (tester) async {
    useTallPhone(tester);
    await open(
      tester,
      storage: seededStorage(
        trips: [
          makeTrip(
            id: 'a',
            name: 'Tokyo',
            change: (t) => t.copyWith(fromAirportCode: 'LHR', toAirportCode: 'HND'),
          ),
          makeTrip(
            id: 'b',
            name: 'Oslo',
            change: (t) => t.copyWith(description: 'A cabin'),
          ),
        ],
        luggages: [makeLuggage(tripId: 'a')],
      ),
    );

    expect(tester.getSemantics(find.bySemanticsLabel('Tokyo, LHR to HND, 1 bag')), isSemantics(isButton: true));
    expect(find.bySemanticsLabel('Oslo, A cabin, 0 bags'), findsOneWidget);
  });

  testWidgets('every icon button on the page is named', (tester) async {
    useTallPhone(tester);
    await open(
      tester,
      storage: seededStorage(trips: [makeTrip(name: 'Rome')]),
    );

    for (final button in tester.widgetList<CircleButton>(find.byType(CircleButton))) {
      expect(button.label, isNotEmpty);
    }
    for (final button in tester.widgetList<DockIconButton>(find.byType(DockIconButton))) {
      expect(button.label, isNotEmpty);
    }
  });
}
