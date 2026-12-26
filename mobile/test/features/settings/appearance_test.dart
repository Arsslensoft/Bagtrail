import 'dart:convert';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/settings/appearance.dart';
import 'package:bagtrail/features/trips/trips_page.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

ProviderContainer _container([Map<String, String> records = const {}]) {
  final container = ProviderContainer(overrides: testOverrides(storage: memoryStorage(records)));
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('appearance', () {
    test('starts dark violet, as the app always was', () {
      final appearance = _container().read(appearanceProvider);

      expect((appearance.scheme, appearance.accent), (SchemeChoice.dark, Accent.violet));
    });

    test('saves a change and tells whoever is watching', () {
      final container = _container();
      final seen = <Appearance>[];
      container.listen(appearanceProvider, (_, next) => seen.add(next), fireImmediately: true);

      container.read(appearanceProvider.notifier).setAccent(Accent.pink);
      container.read(appearanceProvider);

      expect(seen.last.toJson(), {'scheme': 'dark', 'accent': 'pink'});
      expect(jsonDecode(container.read(recordStoreProvider).get(StorageKeys.appearance)!), {'scheme': 'dark', 'accent': 'pink'});
    });

    test('falls back to the defaults for values it does not know', () {
      final container = _container({
        StorageKeys.appearance: jsonEncode({'scheme': 'neon', 'accent': 'plaid'}),
      });

      expect(container.read(appearanceProvider).toJson(), Appearance.defaults.toJson());
    });

    test('reads back what was saved', () {
      final container = _container({
        StorageKeys.appearance: jsonEncode({'scheme': 'system', 'accent': 'lime'}),
      });

      expect(container.read(appearanceProvider).toJson(), {'scheme': 'system', 'accent': 'lime'});
    });

    test('reads a record that is not JSON as the defaults', () {
      final container = _container({StorageKeys.appearance: 'not json'});

      expect(container.read(appearanceProvider).toJson(), Appearance.defaults.toJson());
    });
  });

  group('the scheme the app paints with', () {
    Brightness brightness(WidgetTester tester) => Theme.of(tester.element(find.byType(TripsPage))).brightness;

    testWidgets('follows the choice when it is light or dark', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final (container, _) = await pumpApp(tester);
      await tester.pumpAndSettle();
      expect(brightness(tester), Brightness.dark);

      container.read(appearanceProvider.notifier).setScheme(SchemeChoice.light);
      await tester.pumpAndSettle();

      expect(brightness(tester), Brightness.light);
    });

    testWidgets('follows the phone when the choice is system, and keeps following it', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final (container, _) = await pumpApp(tester);
      container.read(appearanceProvider.notifier).setScheme(SchemeChoice.system);
      await tester.pumpAndSettle();
      expect(brightness(tester), Brightness.dark);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();

      expect(brightness(tester), Brightness.light);
    });
  });

  group('the app theme', () {
    testWidgets('sets the tokens, and repaints on a change', (tester) async {
      final (container, _) = await pumpApp(tester);
      await tester.pumpAndSettle();
      AppColors colors() => tester.element(find.byType(TripsPage)).c;
      expect(colors().bg, const Color(0xFF08090C));

      container.read(appearanceProvider.notifier)
        ..setScheme(SchemeChoice.light)
        ..setAccent(Accent.blue);
      await tester.pumpAndSettle();

      expect(colors().bg, const Color(0xFFF2F3F6));
      expect(colors().accent, const Color(0xFF1F64C8));
    });
  });
}
