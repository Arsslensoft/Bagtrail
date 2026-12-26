import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/scan/barcode_scanner.dart';
import 'package:bagtrail/features/trips/trip_sheet.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'helpers.dart';

final _defaultTripColor = luggageColors[2].hex;

String _colorOf(String label) => luggageColors.firstWhere((c) => c.label == label).hex;

/// A page with a button that opens the trip sheet, keeping what it resolves to.
class _Host extends StatelessWidget {
  const _Host({required this.results, this.existing, this.startWithScanner = false});

  final List<Trip?> results;
  final Trip? existing;
  final bool startWithScanner;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await showTripSheet(context, existing: existing, startWithScanner: startWithScanner)),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

void main() {
  late FakeScanner scanner;
  late List<Trip?> results;

  setUp(() {
    scanner = FakeScanner();
    results = [];
  });

  Future<TripsRepository> setup(WidgetTester tester, {Trip? existing, bool startWithScanner = false, String? phone}) async {
    use24HourClock(tester);
    final container = await pumpScreen(
      tester,
      _Host(results: results, existing: existing, startWithScanner: startWithScanner),
      storage: seededStorage(trips: [?existing]),
      overrides: [...scanner.overrides, if (phone != null) phoneIn(phone)],
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return container.read(tripsRepositoryProvider);
  }

  Future<void> submit(WidgetTester tester, [String label = 'Create']) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  group('trip sheet', () {
    testWidgets('requires a name', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await submit(tester);

      expect(find.text('Name is required'), findsOneWidget);
      expect(trips.trips(), isEmpty);
      expect(find.byType(TripSheet), findsOneWidget);
      expect(results, isEmpty);

      await tester.enterText(fieldOf('Trip name'), 'T');
      await tester.pump();
      expect(find.text('Name is required'), findsNothing);
    });

    testWidgets('saves a cleaned-up trip and closes', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), '  Summer in Lisbon  ');
      await tester.enterText(fieldOf('Flight number'), 'tp1351');
      await tester.enterText(fieldOf('From'), 'lhrx');
      await tester.enterText(fieldOf('To'), 'lis');
      await submit(tester);

      final trip = trips.trips().single;
      expect(trip.toJson(), {
        'id': trip.id,
        'name': 'Summer in Lisbon',
        'color': _defaultTripColor,
        'direction': 'outgoing',
        'flightNumber': 'TP1351',
        'fromAirportCode': 'LHR',
        'toAirportCode': 'LIS',
        'createdAt': isoString(testNow),
        'updatedAt': isoString(testNow),
      });
      expect(find.byType(TripSheet), findsNothing);
      expect(results.single?.id, trip.id);
    });

    testWidgets('saves the chosen direction and colour', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Home');
      await tester.tap(find.text('Incoming'));
      await tester.pump();
      expect(tester.getSemantics(find.bySemanticsLabel('Incoming')), isSemantics(isSelected: true));
      await tester.tap(find.bySemanticsLabel('Mint'));
      await submit(tester);

      final trip = trips.trips().single;
      expect(trip.direction, TripDirection.incoming);
      expect(trip.color, _colorOf('Mint'));
    });

    testWidgets('shows the city of each airport, and swaps them', (tester) async {
      useTallPhone(tester);
      await setup(tester);

      await tester.enterText(fieldOf('From'), 'tun');
      await tester.enterText(fieldOf('To'), 'cdg');
      await tester.pumpAndSettle();
      expect(find.text('Tunis'), findsOneWidget);
      expect(find.text('Paris'), findsOneWidget);

      await tester.tap(find.byTooltip('Swap airports'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'From'), 'CDG');
      expect(textOf(tester, 'To'), 'TUN');
    });

    testWidgets('asks for both airports or neither', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await tester.enterText(fieldOf('From'), 'JFK');
      await submit(tester);

      expect(find.text('Provide both From and To airport codes, or leave both empty.'), findsOneWidget);
      expect(trips.trips(), isEmpty);
    });

    testWidgets('rejects airport codes that are not three letters', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await tester.enterText(fieldOf('From'), 'J1K');
      await tester.enterText(fieldOf('To'), 'LH');
      await submit(tester);

      expect(find.text('Use valid 3-letter IATA airport codes (e.g. JFK, LHR).'), findsOneWidget);
      expect(trips.trips(), isEmpty);
    });

    testWidgets('rejects an arrival before the departure', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await pickDateTime(tester, 'Departure', day: 20, hour: 10, minute: 0);
      await pickDateTime(tester, 'Arrival (optional)', day: 20, hour: 9, minute: 0);
      await submit(tester);

      expect(find.text('Arrival must be after departure.'), findsOneWidget);
      expect(trips.trips(), isEmpty);
    });

    testWidgets('saves local departure and arrival times as ISO timestamps', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await pickDateTime(tester, 'Departure', day: 20, hour: 10, minute: 0);
      await pickDateTime(tester, 'Arrival (optional)', day: 20, hour: 18, minute: 30);
      expect(find.text('Tue, Oct 20, 2026'), findsNWidgets(2));
      expect(find.text('10:00'), findsOneWidget);
      expect(find.text('18:30'), findsOneWidget);
      await submit(tester);

      final trip = trips.trips().single;
      expect(trip.departureAt, isoString(DateTime(2026, 10, 20, 10)));
      expect(trip.arrivalAt, isoString(DateTime(2026, 10, 20, 18, 30)));
    });

    testWidgets('saves the gate, the terminal and a delay', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      expect(find.text('Delayed to (optional)'), findsNothing);
      await pickDateTime(tester, 'Departure', day: 20, hour: 10, minute: 0);
      await pickDateTime(tester, 'Delayed to (optional)', day: 20, hour: 11, minute: 40);
      await tester.enterText(fieldOf('Gate (optional)'), 'k32');
      await tester.enterText(fieldOf('Terminal (optional)'), '2e');
      await submit(tester);

      final trip = trips.trips().single;
      expect([trip.gate, trip.terminal], ['K32', '2E']);
      expect(trip.departureAt, isoString(DateTime(2026, 10, 20, 10)));
      expect(trip.estimatedDepartureAt, isoString(DateTime(2026, 10, 20, 11, 40)));
    });

    testWidgets('drops a delay once the departure is cleared', (tester) async {
      useTallPhone(tester);
      final trips = await setup(
        tester,
        existing: makeTrip(
          change: (t) =>
              t.copyWith(departureAt: isoString(DateTime(2026, 10, 20, 10)), estimatedDepartureAt: isoString(DateTime(2026, 10, 20, 11))),
        ),
      );

      await tester.tap(find.byTooltip('Clear departure'));
      await tester.pump();
      await submit(tester, 'Save');

      expect(trips.trips().single.estimatedDepartureAt, isNull);
    });

    testWidgets('clears an arrival it was given', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await pickDateTime(tester, 'Arrival (optional)', day: 20, hour: 18, minute: 30);
      await tester.tap(find.byTooltip('Clear arrival'));
      await tester.pump();
      await submit(tester);

      expect(trips.trips().single.arrivalAt, isNull);
    });

    testWidgets('edits an existing trip, starting from its values', (tester) async {
      useTallPhone(tester);
      final trip = makeTrip(
        name: 'Tokyo',
        change: (t) => t.copyWith(
          description: 'Spring',
          color: '#06B6D4',
          direction: TripDirection.incoming,
          fromAirportCode: 'LHR',
          toAirportCode: 'HND',
          departureAt: isoString(DateTime(2026, 4, 1, 11, 5)),
        ),
      );
      final trips = await setup(tester, existing: trip);

      expect(find.text('Edit trip'), findsOneWidget);
      expect(textOf(tester, 'Trip name'), 'Tokyo');
      expect(find.text('Wed, Apr 1, 2026'), findsOneWidget);
      expect(find.text('11:05'), findsOneWidget);

      await tester.enterText(fieldOf('Trip name'), 'Tokyo & Kyoto');
      await submit(tester, 'Save');

      expect(trips.trips().single.toJson(), {...trip.toJson(), 'name': 'Tokyo & Kyoto', 'updatedAt': isoString(testNow)});
      expect(results.single?.name, 'Tokyo & Kyoto');
    });

    testWidgets('cancels without saving', (tester) async {
      useTallPhone(tester);
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Trip name'), 'Trip');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(trips.trips(), isEmpty);
      expect(results, [null]);
    });

    group('time zones', () {
      /// Opens the zone picker of the field labelled [label].
      Future<void> openZones(WidgetTester tester, String label) async {
        await tester.tap(find.bySemanticsLabel('$label time zone'));
        await tester.pumpAndSettle();
        expect(find.text('Time zone'), findsOneWidget);
      }

      testWidgets("starts a new flight on the phone's zone, and keeps the zone of a time typed in", (tester) async {
        useTallPhone(tester);
        final trips = await setup(tester, phone: 'Europe/Paris');

        // Paris is two hours ahead of UTC until the clocks go back on 25 October.
        expect(find.text('Paris · UTC+2'), findsNWidgets(2));
        await tester.enterText(fieldOf('Trip name'), 'Lisbon');
        await pickDateTime(tester, 'Departure', day: 20, hour: 10, minute: 0);
        await submit(tester);

        final trip = trips.trips().single;
        expect((trip.departureAt, trip.departureZone), ('2026-10-20T08:00:00.000Z', 'Europe/Paris'));
        // No arrival, so no zone for it.
        expect((trip.arrivalAt, trip.arrivalZone), (null, null));
      });

      testWidgets('types the flight back from Tokyo on the clocks of Tokyo, from a phone in Paris', (tester) async {
        useTallPhone(tester);
        final trips = await setup(tester, phone: 'Europe/Paris');

        await tester.enterText(fieldOf('Trip name'), 'Home');
        await tester.enterText(fieldOf('From'), 'NRT');
        await tester.enterText(fieldOf('To'), 'CDG');
        await pickDateTime(tester, 'Departure', day: 2, months: 1, hour: 10, minute: 30);
        await openZones(tester, 'Departure');
        // Narita's city comes first, then the phone's.
        expect(find.byKey(const ValueKey('zone-Asia/Tokyo-suggested')), findsOneWidget);
        expect(find.byKey(const ValueKey('zone-Europe/Paris-suggested')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('zone-Asia/Tokyo-suggested')));
        await tester.pumpAndSettle();

        // The time typed in stays 10:30, now on the clocks of Tokyo, and so would a delay.
        expect(find.text('10:30'), findsOneWidget);
        expect(find.text('Tokyo · UTC+9'), findsNWidgets(2));
        // Landing at 06:00 in Paris: earlier on the clock, but five and a half hours after leaving.
        await pickDateTime(tester, 'Arrival (optional)', day: 2, hour: 6, minute: 0);
        expect(find.text('Paris · UTC+1'), findsOneWidget);
        await submit(tester);

        expect(find.text('Arrival must be after departure.'), findsNothing);
        final trip = trips.trips().single;
        expect((trip.departureAt, trip.departureZone), ('2026-11-02T01:30:00.000Z', 'Asia/Tokyo'));
        expect((trip.arrivalAt, trip.arrivalZone), ('2026-11-02T05:00:00.000Z', 'Europe/Paris'));
      });

      testWidgets('edits a trip on the clocks of its zones, wherever the phone is', (tester) async {
        useTallPhone(tester);
        final trip = makeTrip(
          name: 'Home',
          change: (t) => t.copyWith(
            direction: TripDirection.incoming,
            departureAt: '2026-11-02T01:30:00.000Z',
            departureZone: 'Asia/Tokyo',
            arrivalAt: '2026-11-02T14:30:00.000Z',
            arrivalZone: 'Europe/Paris',
            estimatedDepartureAt: '2026-11-02T02:10:00.000Z',
          ),
        );
        final trips = await setup(tester, existing: trip, phone: 'America/New_York');

        expect(find.text('10:30'), findsOneWidget);
        expect(find.text('15:30'), findsOneWidget);
        expect(find.text('11:10'), findsOneWidget);
        // The departure's zone, and the delay's, which is the same.
        expect(find.text('Tokyo · UTC+9'), findsNWidgets(2));
        expect(find.text('Paris · UTC+1'), findsOneWidget);

        await submit(tester, 'Save');
        expect(trips.trips().single.toJson(), {...trip.toJson(), 'updatedAt': isoString(testNow)});
      });

      testWidgets("leaves a trip from before trips kept zones as it was, on the phone's clock, until a time changes", (tester) async {
        useTallPhone(tester);
        final trip = makeTrip(
          change: (t) => t.copyWith(direction: TripDirection.outgoing, departureAt: '2026-10-20T08:00:00.000Z'),
        );
        final trips = await setup(tester, existing: trip, phone: 'Europe/Paris');

        expect(find.text('10:00'), findsOneWidget);
        // The departure, the arrival and a delay.
        expect(find.text('Paris · UTC+2'), findsNWidgets(3));
        await submit(tester, 'Save');
        expect(trips.trips().single.toJson(), {...trip.toJson(), 'updatedAt': isoString(testNow)});

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Clear departure'));
        await tester.pump();
        await pickDateTime(tester, 'Departure', day: 21, hour: 10, minute: 0);
        await submit(tester, 'Save');
        final changed = trips.trips().single;
        expect((changed.departureAt, changed.departureZone), ('2026-10-21T08:00:00.000Z', 'Europe/Paris'));
      });

      testWidgets('finds zones by city, region or offset, and says when none matches', (tester) async {
        useTallPhone(tester);
        await setup(tester, phone: 'Europe/Paris');

        await openZones(tester, 'Arrival');
        await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'kolk');
        await tester.pumpAndSettle();
        expect(find.text('Kolkata'), findsOneWidget);
        expect(find.text('UTC+5:30'), findsOneWidget);
        expect(find.text('SUGGESTED'), findsNothing);

        await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'america argentina');
        await tester.pumpAndSettle();
        expect(find.text('Buenos Aires'), findsOneWidget);

        await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'atlantis');
        await tester.pumpAndSettle();
        expect(find.textContaining('No time zone matches “atlantis”'), findsOneWidget);
      });

      testWidgets("places a boarding pass's noon on the clock of the departure's zone", (tester) async {
        useTallPhone(tester);
        final trips = await setup(tester, phone: 'Asia/Tokyo');

        await tester.tap(find.text('Scan boarding pass'));
        await tester.pumpAndSettle();
        await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
        await tester.pumpAndSettle();
        expect(find.text('Fri, Aug 14, 2026'), findsOneWidget);
        expect(find.text('12:00'), findsOneWidget);
        await submit(tester);

        final trip = trips.trips().single;
        expect((trip.departureAt, trip.departureZone), ('2026-08-14T03:00:00.000Z', 'Asia/Tokyo'));
      });
    });

    group('importing from a boarding pass', () {
      Future<void> openScanner(WidgetTester tester) async {
        await tester.tap(find.text('Scan boarding pass'));
        await tester.pumpAndSettle();
        expect(find.byType(ScannerPage), findsOneWidget);
      }

      testWidgets('fills the route, flight, name and a best-guess departure', (tester) async {
        useTallPhone(tester);
        await setup(tester);

        await openScanner(tester);
        expect(scanner.current.config.formats, ScanMode.boardingPass.formats);
        await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
        await tester.pumpAndSettle();

        expect(find.byType(ScannerPage), findsNothing);
        expect(textOf(tester, 'Trip name'), 'YUL to FRA');
        expect(textOf(tester, 'From'), 'YUL');
        expect(textOf(tester, 'To'), 'FRA');
        expect(textOf(tester, 'Flight number'), 'AC834');
        // Day 226 of 2026 at noon.
        expect(find.text('Fri, Aug 14, 2026'), findsOneWidget);
        expect(find.text('12:00'), findsOneWidget);
        expect(find.text('Filled from boarding pass'), findsOneWidget);
        // The pass's own date has no year, so it is read in a leap year, as the Capacitor app did.
        expect(find.text('AC834 · YUL → FRA · Aug 14 · seat 1A'), findsOneWidget);
        expect(find.text('Boarding passes carry the date only — confirm the time.'), findsOneWidget);
      });

      testWidgets('keeps a name the user already typed', (tester) async {
        useTallPhone(tester);
        await setup(tester);

        await tester.enterText(fieldOf('Trip name'), 'Conference');
        await openScanner(tester);
        await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
        await tester.pumpAndSettle();

        expect(textOf(tester, 'Trip name'), 'Conference');
      });

      testWidgets('explains when the scanned code is not a boarding pass', (tester) async {
        useTallPhone(tester);
        await setup(tester);

        await openScanner(tester);
        await scanner.emitScan(tester, '3017620422003');

        // Said over the scanner, which stays open, and in the form behind it.
        expect(find.text('This barcode is not a recognised boarding pass.'), findsOneWidget);
        expect(find.byType(ScannerPage), findsOneWidget);

        await tester.tap(find.byTooltip('Close scanner'));
        await tester.pumpAndSettle();
        expect(find.text('This barcode is not a recognised boarding pass.'), findsOneWidget);
        expect(textOf(tester, 'From'), '');
      });

      testWidgets('opens the scanner first when asked', (tester) async {
        useTallPhone(tester);
        final trips = await setup(tester, startWithScanner: true);

        expect(find.byType(ScannerPage), findsOneWidget);
        await scanner.emitScan(tester, iataSampleBoardingPass, format: ScanFormat.pdf417);
        await tester.pumpAndSettle();
        await submit(tester);

        expect(trips.trips().single.flightNumber, 'AC834');
      });
    });
  });
}
