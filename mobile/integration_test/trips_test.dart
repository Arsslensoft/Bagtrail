import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/trips/trip_detail_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/features/trips/helpers.dart';
import '../test/helpers/test_app.dart';
import 'helpers/device.dart';

/// The trips flow on a phone or simulator, with the records in its files
/// rather than in memory.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('creates a trip and reads it back from the phone after a restart', (tester) async {
    final storage = await openEmptyStorage();
    addTearDown(() => eraseAll(storage));
    await pumpApp(tester, storage: storage);
    await tester.pumpAndSettle();
    expect(find.text('No trips yet'), findsOneWidget);

    await tester.tap(find.text('Create trip'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('Trip name'), 'Paris, autumn');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Paris, autumn'), findsOneWidget);
    await storage.records.flush();

    // The app starts again, reading the records from the phone's files.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, storage: await AppStorage.open());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paris, autumn'));
    await tester.pumpAndSettle();

    expect(find.byType(TripDetailPage), findsOneWidget);
  });
}
