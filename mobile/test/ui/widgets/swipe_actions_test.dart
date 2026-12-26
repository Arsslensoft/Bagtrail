import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

const _content = Key('content');

/// A row named "Tokyo" holding a full-width "Open Tokyo" button, in a list
/// that scrolls, with an "Elsewhere" button under it.
Future<({List<String> opened})> _setup(WidgetTester tester, List<AppAction> actions) async {
  final opened = <String>[];
  await pumpScreen(
    tester,
    Scaffold(
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          SwipeActions(
            label: 'Tokyo',
            actions: actions,
            child: SizedBox(
              key: _content,
              height: 64,
              width: double.infinity,
              child: TextButton(onPressed: () => opened.add('Tokyo'), child: const Text('Open Tokyo')),
            ),
          ),
          const SizedBox(height: 40),
          TextButton(onPressed: () {}, child: const Text('Elsewhere')),
        ],
      ),
    ),
  );
  return (opened: opened);
}

({List<AppAction> actions, List<String> edited, List<String> deleted}) _tripActions() {
  final edited = <String>[];
  final deleted = <String>[];
  return (
    actions: [
      AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () => edited.add('Tokyo')),
      AppAction(
        label: 'Delete',
        icon: Icons.delete_outline_rounded,
        onSelect: () => deleted.add('Tokyo'),
        confirm: const ActionConfirm(title: 'Delete trip?', message: 'Gone for good.', confirmLabel: 'Delete'),
      ),
    ],
    edited: edited,
    deleted: deleted,
  );
}

/// Drags a finger [dx] across the row (and [dy] down) over [duration], and lifts it.
Future<void> _swipe(WidgetTester tester, double dx, {Duration duration = const Duration(milliseconds: 300), double dy = 0}) async {
  await tester.timedDragFrom(tester.getCenter(find.byKey(_content)) + const Offset(100, 0), Offset(dx, dy), duration);
  await tester.pumpAndSettle();
}

/// How far the row has slid, read off where the content now sits.
double _slid(WidgetTester tester) => tester.getTopLeft(find.byKey(_content)).dx - tester.getTopLeft(find.byType(SwipeActions)).dx;

Finder _inSheet(String text) => find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

void main() {
  group('SwipeActions', () {
    testWidgets('slides open under a swipe to the left, without opening what it shows', (tester) async {
      final (:opened) = await _setup(tester, _tripActions().actions);

      await _swipe(tester, -150);

      expect(_slid(tester), -144);
      expect(opened, isEmpty);
    });

    testWidgets('springs back shut after a short, slow swipe', (tester) async {
      await _setup(tester, _tripActions().actions);

      await _swipe(tester, -50, duration: const Duration(milliseconds: 600));

      expect(_slid(tester), 0);
    });

    testWidgets('opens on a quick flick, however short', (tester) async {
      await _setup(tester, _tripActions().actions);

      await _swipe(tester, -40, duration: const Duration(milliseconds: 40));

      expect(_slid(tester), -144);
    });

    testWidgets('leaves a vertical drag to the page to scroll', (tester) async {
      await _setup(tester, _tripActions().actions);

      await _swipe(tester, -40, dy: 120);

      expect(_slid(tester), 0);
    });

    testWidgets('follows the finger only a quarter of the way past its end', (tester) async {
      await _setup(tester, _tripActions().actions);
      final gesture = await tester.startGesture(tester.getCenter(find.byKey(_content)));

      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-224, 0));
      await tester.pump();

      expect(_slid(tester), closeTo(-144 - 100 / 4, 0.01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_slid(tester), -144);
    });

    testWidgets('shuts when the open row is tapped, then opens what it shows on the next tap', (tester) async {
      final (:opened) = await _setup(tester, _tripActions().actions);
      await _swipe(tester, -150);

      // The open row takes the tap itself, so it never reaches the button.
      await tester.tap(find.text('Open Tokyo'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(_slid(tester), 0);
      expect(opened, isEmpty);

      await tester.tap(find.text('Open Tokyo'));
      await tester.pumpAndSettle();
      expect(opened, ['Tokyo']);
    });

    testWidgets('shuts when a press lands elsewhere', (tester) async {
      await _setup(tester, _tripActions().actions);
      await _swipe(tester, -150);

      await tester.tap(find.text('Elsewhere'));
      await tester.pumpAndSettle();

      expect(_slid(tester), 0);
    });

    testWidgets('runs an action and shuts, asking first about a destructive one', (tester) async {
      final (:actions, :edited, :deleted) = _tripActions();
      await _setup(tester, actions);

      await _swipe(tester, -150);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(edited, hasLength(1));
      expect(_slid(tester), 0);

      await _swipe(tester, -150);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);
      expect(_inSheet('Delete trip?'), findsOneWidget);
      await tester.tap(_inSheet('Delete'));
      await tester.pumpAndSettle();
      expect(deleted, hasLength(1));
    });

    testWidgets('opens on a long press or right click', (tester) async {
      await _setup(tester, _tripActions().actions);

      await tester.longPress(find.byKey(_content));
      await tester.pumpAndSettle();
      expect(_slid(tester), -144);

      await tester.tap(find.text('Elsewhere'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_content), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(_slid(tester), -144);
    });

    testWidgets('slides open when a keyboard reaches its actions', (tester) async {
      await _setup(tester, _tripActions().actions);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_slid(tester), 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(find.descendant(of: find.byElementPredicate((e) => e == focused), matching: find.text('Edit')), findsOneWidget);
      expect(_slid(tester), -144);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_slid(tester), 0);
    });

    testWidgets('keeps the destructive action in view and puts the rest behind More past three', (tester) async {
      final put = <String>[];
      AppAction bag(String name) => AppAction(label: 'Put in $name', icon: Icons.luggage_outlined, onSelect: () => put.add(name));
      await _setup(tester, [
        AppAction(label: 'Export', icon: Icons.file_download_outlined, onSelect: () {}),
        bag('Carry-on'),
        bag('Backpack'),
        AppAction(label: 'Remove', icon: Icons.delete_outline_rounded, onSelect: () {}, danger: true),
      ]);

      final labels = tester
          .widgetList<Text>(find.descendant(of: find.byType(SwipeActions), matching: find.byType(Text)))
          .map((t) => t.data);
      expect(labels, ['Open Tokyo', 'More', 'Export', 'Remove']);
      await _swipe(tester, -200);
      expect(_slid(tester), -216);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      final menu = tester.widgetList<Text>(find.descendant(of: find.byType(ActionMenu), matching: find.byType(Text))).map((t) => t.data);
      expect(menu, ['Put in Carry-on', 'Put in Backpack']);
      await tester.tap(find.text('Put in Backpack'));
      await tester.pumpAndSettle();

      expect(put, ['Backpack']);
      expect(_slid(tester), 0);
    });

    testWidgets('offers its actions to screen readers without a swipe', (tester) async {
      final handle = tester.ensureSemantics();
      final (:actions, :edited, deleted: _) = _tripActions();
      await _setup(tester, actions);

      final row = tester.getSemantics(find.descendant(of: find.byType(SwipeActions), matching: find.byType(Semantics)).first);
      expect(row.label, 'Tokyo');
      final ids = row.getSemanticsData().customSemanticsActionIds!;
      expect(ids.map((id) => CustomSemanticsAction.getAction(id)!.label), containsAll(['Edit', 'Delete']));
      row.owner!.performAction(
        row.id,
        SemanticsAction.customAction,
        ids.firstWhere((id) => CustomSemanticsAction.getAction(id)!.label == 'Edit'),
      );
      await tester.pumpAndSettle();
      expect(edited, hasLength(1));
      handle.dispose();
    });
  });
}
