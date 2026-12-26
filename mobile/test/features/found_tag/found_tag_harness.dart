import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/features/found_tag/found_tag_section.dart';
import 'package:bagtrail/features/found_tag/store.dart';
import 'package:bagtrail/features/found_tag/tag_output.dart';
import 'package:bagtrail/features/found_tag/types.dart';
import 'package:bagtrail/ui/theme/app_theme.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../luggage/bag_helpers.dart';

const foundStamp = '2026-10-01T09:00:00.000Z';

const sampleTag = FoundTag(
  luggageId: 'bag-1',
  createdAt: foundStamp,
  label: 'Black Samsonite',
  ownerName: 'Sam',
  phone: '+44 7700 900123',
  email: 'sam@example.com',
  note: 'Reward offered',
);

/// Remembers the codes sent to the printer instead of opening the print dialog.
class FakePrinter implements TagPrinter {
  final printed = <String>[];

  @override
  Future<bool> printTag(String code) async {
    printed.add(code);
    return true;
  }
}

/// A phone with a bag called "Big suitcase", for the found tag's screens.
class FoundTagWorld {
  final storage = seedBags(
    trips: [makeTrip()],
    luggages: [
      makeLuggage(id: 'bag-1', name: 'Big suitcase'),
      makeLuggage(id: 'bag-2', name: 'Backpack'),
    ],
  );
  final sharer = FakeSharer();
  final printer = FakePrinter();

  FoundTagStore get store => FoundTagStore(storage.records);

  /// Pumps [child] in the app's theme with this world, motion reduced.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = Brightness.dark,
    bool reducedMotion = true,
  }) async {
    if (reducedMotion) useReducedMotion(tester);
    usePhoneSize(tester);
    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(storage),
        clockProvider.overrideWithValue(() => testNow),
        fileSharerProvider.overrideWithValue(sharer),
        tagPrinterProvider.overrideWithValue(printer),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildAppTheme(brightness, Accent.violet), debugShowCheckedModeBanner: false, home: child),
      ),
    );
    await tester.pump();
    return container;
  }

  /// Pumps a bag's [FoundTagSection], as the bag page's "Tag & pass" tab shows it.
  Future<ProviderContainer> pumpSection(WidgetTester tester, {String luggageId = 'bag-1'}) => pump(
    tester,
    Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 40),
        children: [FoundTagSection(luggageId: luggageId)],
      ),
    ),
  );
}

/// A phone's screen, 393 by 852 points, until the test ends.
void usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(393, 852) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Scrolls [finder] into view, then taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
