import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

/// The Capacitor app's `Sheet.test.tsx`, against [AppSheet]. Its third case,
/// a centred dialog on a wide screen in the browser, is web only: the app
/// always opens sheets as screens.
void main() {
  Future<List<String>> setup(WidgetTester tester, {Size size = const Size(393, 852)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final closed = <String>[];
    await pumpScreen(
      tester,
      AppSheet(
        title: 'New trip',
        subtitle: 'Where to next',
        onClose: () => closed.add('New trip'),
        actions: [AppButton(label: 'Create', large: true, expand: true, onPressed: () {})],
        children: const [Text('Trip form')],
      ),
    );
    await tester.pumpAndSettle();
    return closed;
  }

  group('Sheet', () {
    testWidgets('opens as a screen of its own on a phone, with a back button that closes it', (tester) async {
      final closed = await setup(tester);

      expect(find.text('New trip'), findsOneWidget);
      expect(find.text('Where to next'), findsOneWidget);
      expect(find.text('Trip form'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);

      await tester.tap(find.byTooltip('Go back'));
      expect(closed, hasLength(1));
    });

    testWidgets('opens as a screen in the mobile app, whatever the screen size', (tester) async {
      await setup(tester, size: const Size(1200, 900));

      expect(find.byTooltip('Go back'), findsOneWidget);
      // The content keeps to the pages' 560px column, centred.
      expect(tester.getTopLeft(find.text('Trip form')).dx, (1200 - 560) / 2);
    });

    testWidgets('names the screen by its title', (tester) async {
      final handle = tester.ensureSemantics();
      await setup(tester);

      expect(tester.getSemantics(find.text('New trip')), matchesSemantics(label: 'New trip', isHeader: true, namesRoute: true));
      handle.dispose();
    });

    testWidgets('leaves no field with the focus on the page under it, so closing it brings back no keyboard', (tester) async {
      late BuildContext page;
      await pumpScreen(
        tester,
        Builder(
          builder: (context) {
            page = context;
            return const Material(child: TextField());
          },
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      for (final open in [
        () => showAppSheet<void>(page, (_) => const AppSheet(title: 'Details')),
        () => showChoiceSheet<int>(page, title: 'Details', choices: const [SheetChoice(1, 'One')]),
      ]) {
        await tester.tap(find.byType(TextField));
        await tester.pump();
        final closed = open();
        await tester.pumpAndSettle();
        expect(find.text('Details'), findsOneWidget);

        Navigator.of(page).pop();
        await tester.pumpAndSettle();
        await closed;
        expect(tester.testTextInput.isVisible, isFalse);
      }
    });

    testWidgets('opens with showAppSheet and resolves to what it pops with', (tester) async {
      String? picked;
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: AppButton(
                label: 'Open',
                onPressed: () async {
                  picked = await showAppSheet<String>(
                    context,
                    (context) => AppSheet(
                      title: 'Pick',
                      actions: [AppButton(label: 'Lisbon', onPressed: () => Navigator.pop(context, 'Lisbon'))],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsOneWidget);
      await tester.tap(find.text('Lisbon'));
      await tester.pumpAndSettle();

      expect(picked, 'Lisbon');
      expect(find.text('Pick'), findsNothing);
    });
  });

  group('showConfirmSheet', () {
    testWidgets('scrolls a long message and keeps its buttons in view', (tester) async {
      tester.view.physicalSize = const Size(393, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      bool? confirmed;
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => confirmed = await showConfirmSheet(
                context,
                title: 'Delete this record?',
                message: List.filled(30, 'Its photos, its videos and the copy on the server go too.').join(' '),
                confirmLabel: 'Delete',
                icon: Icons.delete_outline_rounded,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      // An overflowing sheet would fail the test here.
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    });
  });
}
