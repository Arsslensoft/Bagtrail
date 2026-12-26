import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

AppAction _remove([VoidCallback? onSelect]) => AppAction(
  label: 'Delete',
  icon: Icons.delete_outline_rounded,
  onSelect: onSelect ?? () {},
  confirm: const ActionConfirm(title: 'Delete trip?', message: 'Gone for good.', confirmLabel: 'Delete'),
);

Future<void> _pump(WidgetTester tester, ActionButtons buttons) => pumpScreen(tester, Scaffold(body: Center(child: buttons)));

/// The buttons' names, in order.
List<String> _buttons(WidgetTester tester) => tester
    .widgetList<Tooltip>(find.descendant(of: find.byType(ActionButtons), matching: find.byType(Tooltip)))
    .map((t) => t.message!)
    .toList();

Finder _inSheet(String text) => find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

void main() {
  group('ActionButtons', () {
    testWidgets('shows up to three actions as buttons, the destructive one last', (tester) async {
      var edits = 0;
      await _pump(
        tester,
        ActionButtons(
          semanticLabel: 'Trip options',
          actions: [
            _remove(),
            AppAction(label: 'Export JSON', icon: Icons.file_download_outlined, onSelect: () {}),
            AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () => edits++),
          ],
        ),
      );

      expect(_buttons(tester), ['Export JSON', 'Edit', 'Delete']);
      expect(find.byTooltip('Trip options'), findsNothing);

      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      expect(edits, 1);
    });

    testWidgets('shows a single action as just its button', (tester) async {
      await _pump(tester, ActionButtons(semanticLabel: 'Tag guard options', actions: [_remove()]));

      expect(_buttons(tester), ['Delete']);
      expect(find.byTooltip('Delete'), findsOneWidget);
    });

    testWidgets('asks before a destructive action, and does nothing when cancelled', (tester) async {
      var deletes = 0;
      await _pump(tester, ActionButtons(semanticLabel: 'Trip options', actions: [_remove(() => deletes++)]));

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(_inSheet('Delete trip?'), findsOneWidget);
      await tester.tap(_inSheet('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(deletes, 0);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(_inSheet('Delete'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
    });

    testWidgets('puts more than three actions in a menu', (tester) async {
      var saves = 0;
      await _pump(
        tester,
        ActionButtons(
          semanticLabel: 'List options',
          actions: [
            AppAction(label: 'Export JSON', icon: Icons.file_download_outlined, onSelect: () {}),
            AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () {}),
            AppAction(label: 'Save as template', icon: Icons.bookmark_add_outlined, onSelect: () => saves++),
            _remove(),
          ],
        ),
      );

      expect(find.byTooltip('Edit'), findsNothing);
      await tester.tap(find.byTooltip('List options'));
      await tester.pumpAndSettle();
      final menu = tester.widgetList<Text>(find.descendant(of: find.byType(ActionMenu), matching: find.byType(Text))).map((t) => t.data);
      expect(menu, ['Export JSON', 'Edit', 'Save as template', 'Delete']);

      await tester.tap(find.text('Save as template'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(find.byType(ActionMenu), findsNothing);
    });

    testWidgets('confirms a destructive action picked from the menu', (tester) async {
      var deletes = 0;
      await _pump(
        tester,
        ActionButtons(
          semanticLabel: 'List options',
          actions: [
            for (final label in ['Export JSON', 'Edit', 'Save as template'])
              AppAction(label: label, icon: Icons.circle_outlined, onSelect: () {}),
            _remove(() => deletes++),
          ],
        ),
      );

      await tester.tap(find.byTooltip('List options'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ActionMenu), matching: find.text('Delete')));
      await tester.pumpAndSettle();
      expect(deletes, 0);
      await tester.tap(_inSheet('Delete'));
      await tester.pumpAndSettle();

      expect(deletes, 1);
    });
  });
}
