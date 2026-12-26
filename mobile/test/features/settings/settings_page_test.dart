import 'dart:convert';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/luggage/product_credit.dart';
import 'package:bagtrail/features/settings/appearance.dart';
import 'package:bagtrail/features/settings/settings_page.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../trips/helpers.dart';
import 'fakes.dart';

AppStorage _storage({Map<String, String> records = const {}}) => seededStorage(
  trips: [
    makeTrip(id: 't1', name: 'Lisbon'),
    makeTrip(id: 't2', name: 'Tokyo'),
  ],
  luggages: [
    makeLuggage(id: 'b1', tripId: 't1', products: [makeProduct(quantity: 3)]),
  ],
  records: records,
);

void main() {
  setUp(() {
    // Deleting the data deletes tag guard's signing key, kept there.
    FlutterSecureStorage.setMockInitialValues({'tag_guard_signing_key': 'key'});
  });

  Future<(ProviderContainer, String Function())> open(WidgetTester tester, {String location = Routes.settings, AppStorage? storage}) async {
    useTallPhone(tester);
    // Taller still, so the whole page, down to the version, is on screen.
    tester.view.physicalSize = const Size(1200, 9000);
    final (container, router) = await pumpApp(
      tester,
      location: location,
      storage: storage ?? _storage(),
      overrides: [appVersionProvider.overrideWith((ref) async => '2.3.0 (41)')],
    );
    await tester.pumpAndSettle();
    return (container, () => locationOf(router));
  }

  Finder button(String label) => find.bySemanticsLabel(label);

  group('settings page', () {
    testWidgets('opens from the trips page, even before there are trips, and goes back', (tester) async {
      final (_, location) = await open(tester, location: Routes.home, storage: seededStorage());

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.text('Settings'), findsWidgets);
      expect(location(), '/settings');

      await tester.tap(find.byTooltip('Back to trips'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.text('No trips yet'), findsOneWidget);
    });

    testWidgets('switches the theme and the accent, and keeps them', (tester) async {
      final (container, _) = await open(tester);

      expect(tester.getSemantics(button('Dark')), isSemantics(isSelected: true));
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(button('Light')), isSemantics(isSelected: true));
      expect(find.text('Always light, whatever your phone is set to.'), findsOneWidget);
      expect(Theme.of(tester.element(find.byType(SettingsPage))).brightness, Brightness.light);

      expect(tester.getSemantics(button('Violet')), isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true));
      await tester.tap(find.text('Pink'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(button('Pink')), isSemantics(isChecked: true));
      expect(tester.getSemantics(button('Violet')), isSemantics(isChecked: false));

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Follows your phone, which is'), findsOneWidget);
      expect(container.read(appearanceProvider).toJson(), {'scheme': 'system', 'accent': 'pink'});
      expect(jsonDecode(container.read(appStorageProvider).records.get(StorageKeys.appearance)!), {'scheme': 'system', 'accent': 'pink'});
    });

    testWidgets('sells nothing', (tester) async {
      await open(tester);

      expect(find.textContaining('Get Premium'), findsNothing);
      expect(find.textContaining('Restore purchases'), findsNothing);
      expect(find.textContaining('subscription'), findsNothing);
    });

    testWidgets('shows the app version', (tester) async {
      await open(tester);

      expect(find.text('Version 2.3.0 (41)'), findsOneWidget);
    });

    testWidgets('credits the product databases, with a link to them', (tester) async {
      await open(tester);

      expect(tester.getSemantics(find.bySemanticsLabel(productCreditText)).getSemanticsData().linkUrl, productCreditUrl());
    });

    testWidgets('says that nothing leaves the phone', (tester) async {
      await open(tester);

      expect(find.text(privacyNote), findsOneWidget);
      expect(privacyNote, allOf(contains('no server'), contains('never uses the internet')));
    });

    testWidgets('deletes all data after asking, keeps the theme, and starts the app afresh', (tester) async {
      final (container, location) = await open(
        tester,
        storage: _storage(
          records: {
            StorageKeys.appearance: jsonEncode({'scheme': 'light', 'accent': 'teal'}),
          },
        ),
      );
      final trips = container.read(tripsRepositoryProvider);

      expect(find.text('Kept on this phone: 2 trips, 1 bag and 3 items.'), findsOneWidget);
      await tester.tap(find.text('Delete all data'));
      await tester.pumpAndSettle();
      expect(find.text('Delete all data?'), findsOneWidget);

      await tester.tap(inSheet('Cancel'));
      await tester.pumpAndSettle();
      expect(trips.trips(), hasLength(2));
      expect(find.text('Delete all data?'), findsNothing);

      await tester.tap(find.text('Delete all data'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Delete all'));
      await settleFiles(tester);

      expect(location(), '/');
      expect(find.text('No trips yet'), findsOneWidget);
      expect(trips.trips(), isEmpty);
      expect(container.read(appearanceProvider).toJson(), {'scheme': 'light', 'accent': 'teal'});
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    });
  });
}
