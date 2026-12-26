import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/customs/customs_card.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/features/customs/customs_sheet.dart';
import 'package:bagtrail/features/luggage/luggage_card.dart';
import 'package:bagtrail/features/luggage/luggage_sheet.dart';
import 'package:bagtrail/features/packing/packing_list_card.dart';
import 'package:bagtrail/features/return_check/return_check_card.dart';
import 'package:bagtrail/features/tag_guard/tag_guard_card.dart';
import 'package:bagtrail/features/trips/trip_detail_page.dart';
import 'package:bagtrail/features/trips/trip_sheet.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'helpers.dart';

final _trip = makeTrip(
  id: 'trip-1',
  name: 'Sydney trip',
  change: (t) => t.copyWith(toAirportCode: 'SYD'),
);

void main() {
  late FakeSharer sharer;

  setUp(() => sharer = FakeSharer());

  Future<(TripsRepository, String Function())> open(WidgetTester tester, {AppStorage? storage, String tripId = 'trip-1'}) async {
    final (container, router) = await pumpApp(
      tester,
      location: Routes.trip(tripId),
      storage: storage ?? seededStorage(trips: [_trip]),
      overrides: [sharer.asOverride, ...FakeScanner().overrides],
    );
    await tester.pumpAndSettle();
    return (container.read(tripsRepositoryProvider), () => locationOf(router));
  }

  group('trip detail page', () {
    testWidgets('says so when the trip does not exist', (tester) async {
      useTallPhone(tester);
      await open(tester, tripId: 'missing');

      expect(find.text('Trip not found.'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(Notice), matching: find.text('Go back')));
      await tester.pumpAndSettle();

      expect(find.text('Trips'), findsWidgets);
    });

    testWidgets('starts with no bags, and leaves customs to its card', (tester) async {
      useTallPhone(tester);
      await open(tester);

      expect(find.text('Sydney trip'), findsOneWidget);
      expect(find.text('No bags yet'), findsOneWidget);
      expect(find.byType(CustomsCard), findsOneWidget);
      expect(find.byType(PackingListCard), findsOneWidget);
      expect(find.byType(ReturnCheckCard), findsOneWidget);
      // Tag guard watches bags, so it waits for the first one.
      expect(find.byType(TagGuardCard), findsNothing);
      expect(find.text('Scan items'), findsNothing);
    });

    testWidgets('adds a bag to the trip', (tester) async {
      useTallPhone(tester);
      final (trips, _) = await open(tester);

      await tester.tap(find.text('Add bag'));
      await tester.pumpAndSettle();
      await tester.enterText(fieldOf('Name'), 'Carry-on');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(find.text('Carry-on'), findsOneWidget);
      expect(find.textContaining('0 products', findRichText: true), findsOneWidget);
      final bag = trips.luggages().single;
      expect((bag.tripId, bag.name), ('trip-1', 'Carry-on'));
      expect(find.byType(TagGuardCard), findsOneWidget);
    });

    testWidgets('adds the first bag from the empty state', (tester) async {
      useTallPhone(tester);
      await open(tester);

      await tester.tap(find.text('Add your first bag'));
      await tester.pumpAndSettle();

      expect(find.byType(LuggageSheet), findsOneWidget);
      expect(find.text('New bag'), findsOneWidget);
    });

    testWidgets('only lists the bags of this trip, and filters them', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            _trip,
            makeTrip(id: 'other'),
          ],
          luggages: [
            makeLuggage(
              id: '1',
              name: 'Carry-on',
              change: (l) => l.copyWith(description: 'Cabin'),
            ),
            makeLuggage(id: '2', name: 'Checked bag'),
            makeLuggage(id: '3', tripId: 'other', name: 'Not mine'),
          ],
        ),
      );

      expect(find.text('Carry-on'), findsOneWidget);
      expect(find.text('Not mine'), findsNothing);

      await tester.tap(find.byTooltip('Search bags'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Search bags...'), 'cabin');
      await tester.pumpAndSettle();
      expect(find.text('Checked bag'), findsNothing);
      expect(find.text('Carry-on'), findsOneWidget);
      // The "New bag" tile is for the whole list, not a search.
      expect(find.text('New bag'), findsNothing);

      await tester.enterText(find.widgetWithText(TextField, 'Search bags...'), 'tote');
      await tester.pumpAndSettle();
      expect(find.text('No bags match your search.'), findsOneWidget);
    });

    testWidgets('opens a bag and comes back', (tester) async {
      useTallPhone(tester);
      final (_, location) = await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
        ),
      );

      await tester.tap(find.text('Carry-on'));
      await tester.pumpAndSettle();

      expect(location(), '/trips/trip-1/luggage/bag-1');
      expect(find.text('No products yet'), findsOneWidget);

      await tester.tap(find.byTooltip('Go back').last);
      await tester.pumpAndSettle();
      expect(find.byType(TripDetailPage), findsOneWidget);
      expect(find.text('Sydney trip'), findsOneWidget);
    });

    testWidgets('deletes a bag after confirmation', (tester) async {
      useTallPhone(tester);
      final (trips, _) = await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
        ),
      );

      await tapRowAction(tester, 'Carry-on', 'Delete');
      expect(find.text('Delete luggage?'), findsOneWidget);
      await tester.tap(inSheet('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('No bags yet'), findsOneWidget);
      expect(trips.luggages(), isEmpty);
    });

    testWidgets('renames a bag', (tester) async {
      useTallPhone(tester);
      final (trips, _) = await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
        ),
      );

      await tapRowAction(tester, 'Carry-on', 'Edit');
      await tester.enterText(fieldOf('Name'), 'Cabin bag');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(find.text('Cabin bag'), findsOneWidget);
      expect(trips.luggages().single.name, 'Cabin bag');
    });

    testWidgets('saves a bag as a JSON file', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
        ),
      );

      await tapRowAction(tester, 'Carry-on', 'Save as JSON');

      final saved = sharer.saved.single;
      expect(saved.fileName, matches(RegExp(r'^Carry_on_\d{4}-\d{2}-\d{2}\.json$')));
      expect(saved.copy.title, 'Bag export: Carry-on');
      expect((jsonDecode(saved.json) as Map<String, Object?>)['app'], 'lo-bag');
    });

    testWidgets('counts the bags, the items and what to declare', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [
            makeLuggage(
              id: 'bag-1',
              name: 'Carry-on',
              products: [
                makeProduct(name: 'Vodka', quantity: 2),
                makeProduct(id: 'p2', barcode: '2', name: 'Socks', quantity: 3),
              ],
            ),
            makeLuggage(id: 'bag-2', name: 'Backpack'),
          ],
        ),
      );

      expect(find.bySemanticsLabel('2 Bags'), findsOneWidget);
      expect(find.bySemanticsLabel('5 Items'), findsOneWidget);
      expect(find.bySemanticsLabel('1 Declare'), findsOneWidget);
      expect(find.descendant(of: find.byType(LuggageCard).first, matching: find.text('1 declare')), findsOneWidget);
      expect(find.textContaining('5 items · 2 products', findRichText: true), findsOneWidget);
      expect(find.text('No tag yet'), findsNWidgets(2));
    });

    testWidgets('counts each item to declare once, and not electronics', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [
            makeLuggage(
              products: [
                makeProduct(id: 'laptop', barcode: '1', name: 'Laptop'),
                makeProduct(id: 'pills', barcode: '2', name: 'Paracetamol'),
                makeProduct(id: 'butter', barcode: '3', name: 'Butter', quantity: 2),
              ],
            ),
          ],
        ),
      );

      expect(find.bySemanticsLabel('2 Declare'), findsOneWidget);
      expect(find.descendant(of: find.byType(LuggageCard), matching: find.text('2 declare')), findsOneWidget);
    });

    testWidgets('shows the route, the flight and the time to departure', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [
            _trip.copyWith(
              fromAirportCode: 'CDG',
              flightNumber: 'QF2',
              description: 'Visiting family',
              departureAt: '2026-10-17T10:30:00.000Z',
              arrivalAt: '2026-10-18T20:45:00.000Z',
            ),
          ],
        ),
      );

      expect(find.bySemanticsLabel('CDG'), findsOneWidget);
      expect(find.bySemanticsLabel('SYD'), findsOneWidget);
      expect(find.text('Paris'), findsOneWidget);
      expect(find.text('Sydney'), findsOneWidget);
      expect(find.text('QF2'), findsOneWidget);
      expect(find.text('Visiting family'), findsOneWidget);
      expect(find.text('34h 15m'), findsOneWidget);
      expect(find.text('Departs in '), findsOneWidget);
      expect(find.text('2d 2h'), findsOneWidget);
      expect(find.textContaining('Outgoing · ', findRichText: true), findsOneWidget);
    });

    testWidgets("shows each time on its airport's clock, with the zone where the phone's reads differently", (tester) async {
      useTallPhone(tester);
      // The flight back from Tokyo at 10:30 Tokyo time, landing in Paris at
      // 15:30 Paris time, seen from a phone in Paris.
      final back = _trip.copyWith(
        fromAirportCode: 'NRT',
        toAirportCode: 'CDG',
        departureAt: '2026-11-02T01:30:00.000Z',
        departureZone: 'Asia/Tokyo',
        arrivalAt: '2026-11-02T14:30:00.000Z',
        arrivalZone: 'Europe/Paris',
      );
      final (container, _) = await pumpApp(
        tester,
        location: Routes.trip('trip-1'),
        storage: seededStorage(trips: [back]),
        overrides: [sharer.asOverride, ...FakeScanner().overrides, phoneIn('Europe/Paris')],
      );
      await tester.pumpAndSettle();

      // CLDR puts a narrow no-break space before AM and PM.
      expect(find.text('10:30\u202fAM'), findsOneWidget);
      expect(find.text('UTC+9'), findsOneWidget);
      expect(find.text('03:30\u202fPM'), findsOneWidget);
      expect(find.text('13h 00m'), findsOneWidget);

      // A trip from before trips kept zones reads on the phone's clock, as it did.
      container.read(tripsRepositoryProvider).updateTrip('trip-1', (trip) => trip.copyWith(departureZone: null, arrivalZone: null));
      await tester.pumpAndSettle();
      expect(find.text('02:30\u202fAM'), findsOneWidget);
      expect(find.textContaining('UTC'), findsNothing);
    });

    testWidgets("takes a delay on the clock of the departure's zone", (tester) async {
      useTallPhone(tester);
      // Wider than most, for the test font's square letters in "Delayed, departs in 7h 30m".
      tester.view.physicalSize = const Size(1500, 4200);
      use24HourClock(tester);
      // 23:00 in Tokyo tonight, seen from a phone in Paris.
      final (container, _) = await pumpApp(
        tester,
        location: Routes.trip('trip-1'),
        storage: seededStorage(
          trips: [_trip.copyWith(flightNumber: 'NH216', departureAt: '2026-10-15T14:00:00.000Z', departureZone: 'Asia/Tokyo')],
        ),
        overrides: [sharer.asOverride, ...FakeScanner().overrides, phoneIn('Europe/Paris')],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gate or delay changed?'));
      await tester.pumpAndSettle();
      expect(find.text('Tokyo · UTC+9'), findsOneWidget);
      expect(find.text('Scheduled 11:00\u202fPM'), findsOneWidget);
      await pickDateTime(tester, 'Delayed to (optional)', day: 16, hour: 0, minute: 30);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(container.read(tripsRepositoryProvider).tripById('trip-1')!.estimatedDepartureAt, '2026-10-15T15:30:00.000Z');
      expect(find.text('Delayed to 12:30\u202fAM UTC+9'), findsOneWidget);
    });

    testWidgets('asks for the gate or a delay on the day, and shows what was typed in', (tester) async {
      useTallPhone(tester);
      final (trips, _) = await open(
        tester,
        storage: seededStorage(
          trips: [_trip.copyWith(fromAirportCode: 'CDG', flightNumber: 'QF2', departureAt: '2026-10-15T14:00:00.000Z')],
        ),
      );

      expect(find.text('Gate or delay changed?'), findsOneWidget);
      expect(find.text('Type in what the airport shows'), findsOneWidget);
      await tester.tap(find.text('Gate or delay changed?'));
      await tester.pumpAndSettle();
      expect(find.text('Check on FlightAware'), findsOneWidget);
      await tester.enterText(fieldOf('Gate (optional)'), 'k32');
      await tester.enterText(fieldOf('Terminal (optional)'), '2e');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final trip = trips.tripById('trip-1')!;
      expect([trip.gate, trip.terminal, trip.estimatedDepartureAt], ['K32', '2E', null]);
      expect(find.text('Gate K32 · Terminal 2E'), findsOneWidget);
      expect(find.text('T2E · Gate K32'), findsOneWidget);
    });

    testWidgets('opens the customs check from the customs reminder', (tester) async {
      useTallPhone(tester);
      final (container, router) = await pumpApp(
        tester,
        location: Routes.customs('trip-1'),
        storage: seededStorage(
          trips: [_trip],
          luggages: [
            makeLuggage(products: [makeProduct()]),
          ],
        ),
        overrides: [sharer.asOverride, ...FakeScanner().overrides],
      );
      await tester.pumpAndSettle();
      await tester.pump(customsMinAnalysis);
      await tester.pumpAndSettle();

      expect(find.byType(CustomsSheet), findsOneWidget);
      expect(router.state.uri.path, '/trips/trip-1');
    });

    testWidgets('leaves the gate row out while the flight is days away', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(trips: [_trip.copyWith(departureAt: '2026-10-17T10:30:00.000Z')]),
      );

      expect(find.text('Gate or delay changed?'), findsNothing);
    });

    testWidgets('scans into the bag changed last, from the dock', (tester) async {
      useTallPhone(tester);
      final (_, location) = await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [
            makeLuggage(
              id: 'old',
              name: 'Old',
              change: (l) => l.copyWith(updatedAt: '2026-01-01T00:00:00.000Z'),
            ),
            makeLuggage(
              id: 'new',
              name: 'New',
              change: (l) => l.copyWith(updatedAt: '2026-10-01T00:00:00.000Z'),
            ),
          ],
        ),
      );

      await tester.tap(find.text('Scan items'));
      // The scan page's camera keeps its viewfinder moving, so it never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(location(), '/trips/trip-1/luggage/new/scan');
    });

    testWidgets('exports the trip from the dock', (tester) async {
      useTallPhone(tester);
      await open(
        tester,
        storage: seededStorage(
          trips: [_trip],
          luggages: [makeLuggage(name: 'Carry-on')],
        ),
      );

      await tester.tap(find.byTooltip('Export trip'));
      await tester.pumpAndSettle();

      expect(sharer.saved.single.copy.title, 'Trip export: Sydney trip');
    });

    testWidgets('edits the trip from its options', (tester) async {
      useTallPhone(tester);
      final (trips, _) = await open(
        tester,
        storage: seededStorage(trips: [_trip.copyWith(fromAirportCode: 'CDG')]),
      );

      await tester.tap(find.descendant(of: find.byType(ActionButtons), matching: find.byIcon(Icons.edit_outlined)));
      await tester.pumpAndSettle();
      expect(find.byType(TripSheet), findsOneWidget);
      await tester.enterText(fieldOf('Trip name'), 'Sydney and Melbourne');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Sydney and Melbourne'), findsOneWidget);
      expect(trips.trips().single.name, 'Sydney and Melbourne');
    });

    testWidgets('deletes the trip from its options and goes home', (tester) async {
      useTallPhone(tester);
      final (trips, location) = await open(
        tester,
        storage: seededStorage(trips: [_trip], luggages: [makeLuggage()]),
      );

      await tester.tap(find.descendant(of: find.byType(ActionButtons), matching: find.byIcon(Icons.delete_outline_rounded)));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Delete'));
      await tester.pumpAndSettle();

      expect(location(), '/');
      expect(find.text('Trip not found.'), findsNothing);
      expect(find.text('No trips yet'), findsOneWidget);
      expect(trips.trips(), isEmpty);
      expect(trips.luggages(), isEmpty);
    });
  });
}
