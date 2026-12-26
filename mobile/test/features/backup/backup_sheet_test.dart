import 'dart:convert';

import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/backup/backup_file.dart';
import 'package:bagtrail/features/backup/backup_sheet.dart';
import 'package:bagtrail/features/settings/settings_page.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_media_picker.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../trips/helpers.dart';
import 'phones.dart';

/// Waits for the key, which is made on another isolate, in real time.
Future<void> _waitForKey(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
  }
}

void main() {
  testWidgets('saves a sealed backup from settings, and restores it on another phone', (tester) async {
    useTallPhone(tester);
    // Taller still, so the whole settings page is on screen.
    tester.view.physicalSize = const Size(1200, 7500);
    final sharer = FakeSharer();
    final storage = seededStorage(
      trips: [makeTrip(id: 't1', name: 'Lisbon')],
      luggages: [makeLuggage(id: 'bag-1', tripId: 't1', name: 'Case')],
    );
    await pumpApp(
      tester,
      location: Routes.settings,
      storage: storage,
      overrides: [sharer.asOverride, appVersionProvider.overrideWith((ref) async => '2.0.0')],
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save a backup'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('Passphrase'), 'short');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await tester.enterText(fieldOf('Passphrase'), 'beach holiday');
    await tester.enterText(fieldOf('The passphrase again'), 'beach holidays');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('The two passphrases aren’t the same.'), findsOneWidget);
    await tester.enterText(fieldOf('The passphrase again'), 'beach holiday');
    await tester.tap(find.text('Save'));
    await _waitForKey(tester);

    expect(find.textContaining('Saved. Keep the passphrase'), findsOneWidget);
    final saved = sharer.saved.single;
    expect(saved.fileName, 'bagtrail-backup-2026-10-15.json');
    expect(saved.json, isNot(contains('Lisbon')));

    // Another phone, with nothing on it, restores the file.
    await tester.pumpWidget(const SizedBox());
    final picker = FakeMediaPicker()
      ..queueFile(saved.fileName, utf8.encode(saved.json))
      ..queueFile(saved.fileName, utf8.encode(saved.json));
    final (other, _) = await pumpApp(
      tester,
      location: Routes.settings,
      overrides: [picker.asOverride, appVersionProvider.overrideWith((ref) async => '2.0.0')],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore a backup'));
    await tester.pumpAndSettle();
    expect(picker.extensions.single, ['json']);
    await tester.enterText(fieldOf('Passphrase'), 'wrong passphrase');
    await tester.tap(find.text('Restore'));
    await _waitForKey(tester);
    expect(find.text('That passphrase doesn’t open this backup, or the file was changed.'), findsOneWidget);

    await tester.enterText(fieldOf('Passphrase'), 'beach holiday');
    await tester.tap(find.text('Restore'));
    await _waitForKey(tester);
    expect(find.textContaining('Restored 1 trip, 1 bag and 0 items.'), findsOneWidget);
    expect(other.read(tripsRepositoryProvider).trips().single.name, 'Lisbon');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Kept on this phone: 1 trip, 1 bag and 0 items.'), findsOneWidget);

    // Again: nothing new.
    await tester.tap(find.text('Restore a backup'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('Passphrase'), 'beach holiday');
    await tester.tap(find.text('Restore'));
    await _waitForKey(tester);
    expect(find.text('Nothing new: this phone already has everything in the backup.'), findsOneWidget);
  });

  testWidgets('closing the sheet while a backup opens leaves the phone as it was', (tester) async {
    useTallPhone(tester);
    tester.view.physicalSize = const Size(1200, 7500);
    final phone = TestPhone('a');
    phone.repo.saveTrips([makeTrip(id: 't1', name: 'Lisbon')]);
    final file = (await tester.runAsync(() => sealBackup(phone.replica.records(), 'beach holiday', now: testNow, kdf: BackupKdf.fast)))!;
    final picker = FakeMediaPicker()..queueFile('bagtrail-backup.json', utf8.encode(file));
    final (container, _) = await pumpApp(
      tester,
      location: Routes.settings,
      overrides: [picker.asOverride, appVersionProvider.overrideWith((ref) async => '2.0.0')],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore a backup'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('Passphrase'), 'beach holiday');
    await tester.tap(find.text('Restore'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(BackupSheet))).pop();
    await tester.pumpAndSettle();
    await _waitForKey(tester);

    expect(find.byType(BackupSheet), findsNothing);
    expect(container.read(tripsRepositoryProvider).trips(), isEmpty);
  });
}
