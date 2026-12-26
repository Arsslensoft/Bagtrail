import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

/// Screen readers press buttons through their semantics, not by touch, so
/// each one needs a tap action on the node that carries its name.
void main() {
  testWidgets('AppButton is a button screen readers can press', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: Center(
          child: AppButton(label: 'New trip', onPressed: () => taps++),
        ),
      ),
    );

    final node = tester.getSemantics(find.byType(AppButton));
    expect(node, isSemantics(label: 'New trip', isButton: true, hasTapAction: true));
    tester.semantics.tap(find.semantics.byLabel('New trip'));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('a disabled AppButton says so and takes no taps', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      const Scaffold(
        body: Center(child: AppButton(label: 'New trip')),
      ),
    );

    expect(
      tester.getSemantics(find.byType(AppButton)),
      isSemantics(label: 'New trip', isButton: true, isEnabled: false, hasTapAction: false),
    );
    handle.dispose();
  });

  testWidgets('CircleButton is named by its label and can be pressed', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: Center(
          child: CircleButton(icon: Icons.search_rounded, label: 'Search', onPressed: () => taps++),
        ),
      ),
    );

    tester.semantics.tap(find.semantics.byLabel('Search'));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('icon buttons give screen readers their label once, without the tooltip again', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      Scaffold(
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleButton(icon: Icons.arrow_back_rounded, label: 'Go back', onPressed: () {}),
              DockIconButton(icon: Icons.ios_share_rounded, label: 'Share', onPressed: () {}),
            ],
          ),
        ),
      ),
    );

    for (final label in ['Go back', 'Share']) {
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node, isSemantics(label: label, isButton: true));
      expect(node.getSemanticsData().tooltip, isEmpty);
    }
    // And the long press still shows the tooltip.
    expect(find.byTooltip('Go back'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a flat CircleButton keeps a 44px target', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: Center(
          child: CircleButton(icon: Icons.close_rounded, label: 'Dismiss', flat: true, onPressed: () {}),
        ),
      ),
    );

    expect(tester.getSize(find.byType(CircleButton)), const Size(44, 44));
  });

  testWidgets('SegmentedControl segments can be picked by a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    final picked = <int>[];
    await pumpScreen(
      tester,
      Scaffold(
        body: Center(
          child: SegmentedControl<int>(
            options: const [SegmentOption(0, 'Items'), SegmentOption(1, 'Tag & pass')],
            value: 0,
            onChanged: picked.add,
          ),
        ),
      ),
    );

    expect(tester.getSemantics(find.text('Items')), isSemantics(label: 'Items', isButton: true, isSelected: true));
    tester.semantics.tap(find.semantics.byLabel('Tag & pass'));
    expect(picked, [1]);
    handle.dispose();
  });
}
