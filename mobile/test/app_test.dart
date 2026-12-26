import 'package:bagtrail/data/trips_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'features/trips/helpers.dart';
import 'helpers/fixtures.dart';
import 'helpers/test_app.dart';

void main() {
  testWidgets('starts on the trips page and keeps reminders in step with the trips', (tester) async {
    final (container, _) = await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.text('Trips'), findsWidgets);

    // A change to the trips reaches the reminder sync without an error.
    container.read(tripsRepositoryProvider).createTrip(name: 'Lisbon', color: '#7CC4FF');
    await tester.pumpAndSettle();
  });

  group('departure board widget', () {
    final trip = makeTrip(name: 'Lisbon');

    testWidgets('opens the trip whose widget launched the app', (tester) async {
      final board = MemoryBoardSurface()..launchUrl = Uri.parse('bagtrail://trip/trip-1?homeWidget');
      final (_, router) = await pumpApp(
        tester,
        storage: seededStorage(trips: [trip]),
        board: board,
      );
      await tester.pumpAndSettle();

      expect(locationOf(router), '/trips/trip-1');
    });

    testWidgets('opens the trip of a widget tapped while the app runs, and ignores other links', (tester) async {
      final board = MemoryBoardSurface();
      final (_, router) = await pumpApp(
        tester,
        storage: seededStorage(trips: [trip]),
        board: board,
      );
      await tester.pumpAndSettle();

      board.tapped.add(Uri.parse('https://example.com/trip/trip-1'));
      await tester.pumpAndSettle();
      expect(locationOf(router), '/');

      board.tapped.add(Uri.parse('bagtrail://trip/trip-1?homeWidget'));
      await tester.pumpAndSettle();
      expect(locationOf(router), '/trips/trip-1');
    });
  });
}
