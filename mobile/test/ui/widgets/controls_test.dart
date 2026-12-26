import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

/// Pumps [build] with a value it can change, as a page holding state would.
/// Motion stays on: tests that want it still wrap their widget in [_reduced].
Future<void> _stateful<T>(WidgetTester tester, T initial, Widget Function(T value, ValueChanged<T> set) build) => pumpScreen(
  tester,
  Scaffold(
    body: Center(
      child: _Holder<T>(initial: initial, build: build),
    ),
  ),
  reducedMotion: false,
);

/// [child] as the phone shows it when asked for less motion.
Widget _reduced(Widget child) => Builder(
  builder: (context) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child),
);

class _Holder<T> extends StatefulWidget {
  const _Holder({required this.initial, required this.build});

  final T initial;
  final Widget Function(T value, ValueChanged<T> set) build;

  @override
  State<_Holder<T>> createState() => _HolderState<T>();
}

class _HolderState<T> extends State<_Holder<T>> {
  late T _value = widget.initial;

  @override
  Widget build(BuildContext context) => widget.build(_value, (value) => setState(() => _value = value));
}

void main() {
  group('ToggleChip', () {
    testWidgets('is announced as a toggle that flips when tapped', (tester) async {
      final handle = tester.ensureSemantics();
      await _stateful<bool>(tester, false, (on, set) => ToggleChip(selected: on, onTap: () => set(!on), label: 'Declare', count: 3));

      expect(
        tester.getSemantics(find.byType(ToggleChip)),
        matchesSemantics(label: 'Declare, 3', isButton: true, hasToggledState: true, hasTapAction: true),
      );
      await tester.tap(find.text('Declare'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(ToggleChip)),
        matchesSemantics(label: 'Declare, 3', isButton: true, hasToggledState: true, isToggled: true, hasTapAction: true),
      );
      handle.dispose();
    });
  });

  group('ColorSwatches', () {
    testWidgets('offers the bag colours as a radio group and picks one', (tester) async {
      final handle = tester.ensureSemantics();
      await _stateful<String>(tester, luggageColors[0].hex, (value, set) => ColorSwatches(value: value, onChanged: set));

      expect(find.text('Color'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sand')),
        matchesSemantics(
          label: 'Sand',
          isButton: true,
          hasCheckedState: true,
          isChecked: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.bySemanticsLabel('Mint'));
      await tester.pumpAndSettle();

      expect(tester.getSemantics(find.bySemanticsLabel('Mint')), isSemantics(isChecked: true));
      expect(tester.getSemantics(find.bySemanticsLabel('Sand')), isSemantics(isChecked: false));
      handle.dispose();
    });
  });

  group('AnimatedCheckbox', () {
    testWidgets('ticks and unticks, naming what it ticks', (tester) async {
      final handle = tester.ensureSemantics();
      await _stateful<bool>(tester, false, (on, set) => AnimatedCheckbox(value: on, onChanged: set, semanticLabel: 'Packed T-shirts'));

      await tester.tap(find.byType(AnimatedCheckbox));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(AnimatedCheckbox)),
        matchesSemantics(
          label: 'Packed T-shirts',
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      expect(tester.getSize(find.byType(AnimatedCheckbox)), const Size(44, 44));
      handle.dispose();
    });
  });

  group('SwitchRow', () {
    testWidgets('switches when the row is tapped anywhere', (tester) async {
      await _stateful<bool>(
        tester,
        false,
        (on, set) => SwitchRow(title: 'Reminders', subtitle: 'The day before you fly', value: on, onChanged: set),
      );

      await tester.tap(find.text('The day before you fly'));
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });
  });

  group('SearchField', () {
    testWidgets('clears what was typed with its clear button', (tester) async {
      final typed = <String>[];
      await pumpScreen(
        tester,
        Scaffold(
          body: SearchField(hint: 'Search bags...', onChanged: typed.add),
        ),
      );

      expect(find.byTooltip('Clear search'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Carry');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      expect(typed, ['Carry', '']);
      expect(find.text('Carry'), findsNothing);
    });
  });

  group('SplitFlap', () {
    testWidgets('reads out the code and flips in each letter', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(
        tester,
        const Scaffold(
          body: Center(
            child: SplitFlap(code: 'LIS', size: FlapSize.lg),
          ),
        ),
      );

      expect(find.bySemanticsLabel('LIS'), findsOneWidget);
      // Edge-on at first, the tiles are drawn once they have flipped in.
      expect(find.byType(Transform), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(SplitFlap), matching: find.byType(Transform)), findsNothing);
      expect(find.text('L'), findsOneWidget);
      handle.dispose();
    });
  });

  group('RouteArc', () {
    testWidgets('lands once and settles', (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: Center(child: RouteArc(width: 112, height: 52, mode: RouteArcMode.once)),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('keeps flying in a loop, and holds still when motion is reduced', (tester) async {
      await pumpScreen(tester, const Scaffold(body: Center(child: RouteArc(width: 96, height: 48))), reducedMotion: false);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.hasScheduledFrame, isTrue);

      await pumpScreen(tester, _reduced(const Scaffold(body: Center(child: RouteArc(width: 96, height: 48)))));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('ProgressBar', () {
    testWidgets('keeps its whole track when its place lets it be narrower', (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: Align(alignment: Alignment.centerLeft, child: ProgressBar(value: 0.25)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(ProgressBar)).width, 200);
    });
  });

  group('ProgressRing', () {
    testWidgets('reads out how many are done, and draws a check once all are', (tester) async {
      final handle = tester.ensureSemantics();
      await _stateful<int>(
        tester,
        3,
        (done, set) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProgressRing.count(done: done, total: 10, semanticLabel: 'Items packed'),
            AppButton(label: 'Pack all', onPressed: () => set(10)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.getSemantics(find.byType(ProgressRing)), matchesSemantics(label: 'Items packed', value: '3 of 10'));
      expect(find.text('of 10'), findsOneWidget);
      await tester.tap(find.text('Pack all'));
      await tester.pumpAndSettle();
      expect(find.text('of 10'), findsNothing);
      expect(find.byType(AnimatedCheck), findsOneWidget);
      handle.dispose();
    });
  });

  group('StepProgress', () {
    testWidgets('reads out the step it is on', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(tester, const Scaffold(body: StepProgress(labels: ['Bags', 'Photos', 'Seal'], current: 1)));
      await tester.pumpAndSettle();

      expect(tester.getSemantics(find.byType(StepProgress)), matchesSemantics(label: 'Progress', value: 'Step 2 of 3: Photos'));
      expect(find.text('2/3 · Photos'), findsOneWidget);
      handle.dispose();
    });
  });

  group('Countdown', () {
    testWidgets('counts down to the departure on the fixed clock', (tester) async {
      final handle = tester.ensureSemantics();
      final departure = testNow.add(const Duration(days: 2, hours: 4, minutes: 17, seconds: 9));
      await pumpScreen(
        tester,
        Scaffold(
          body: Center(child: Countdown(target: departure)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('2 days 04 hours 17 minutes'), findsOneWidget);
      handle.dispose();
    });
  });

  group('celebrate', () {
    testWidgets('bursts over the page and clears itself away', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: AppButton(label: 'Done', onPressed: () => celebrate(context)),
            ),
          ),
        ),
        reducedMotion: false,
      );
      final layers = find.byType(CustomPaint).evaluate().length;

      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CustomPaint).evaluate().length, greaterThan(layers));
      await tester.pumpAndSettle();
      expect(find.byType(CustomPaint).evaluate().length, layers);
    });

    testWidgets('only taps the phone when motion is reduced', (tester) async {
      await pumpScreen(
        tester,
        _reduced(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: AppButton(label: 'Done', onPressed: () => celebrate(context)),
              ),
            ),
          ),
        ),
      );
      final layers = find.byType(CustomPaint).evaluate().length;

      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(find.byType(CustomPaint).evaluate().length, layers);
    });
  });

  group('ConfettiBurst', () {
    testWidgets('bursts when its trigger changes, not when first built', (tester) async {
      await _stateful<String?>(
        tester,
        null,
        (trigger, set) => ConfettiBurst(
          trigger: trigger,
          child: AppButton(label: 'Seal', onPressed: () => set('sealed')),
        ),
      );
      final layers = find.byType(CustomPaint).evaluate().length;

      await tester.tap(find.text('Seal'));
      await tester.pump();
      expect(find.byType(CustomPaint).evaluate().length, layers + 1);
      await tester.pumpAndSettle();
    });
  });

  group('SlideSwitcher', () {
    testWidgets('slides the next view in and the last one out', (tester) async {
      await _stateful<int>(
        tester,
        0,
        (step, set) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SlideSwitcher(child: Text('Step $step', key: ValueKey(step))),
            AppButton(label: 'Next', onPressed: () => set(step + 1)),
          ],
        ),
      );

      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Step 0'), findsOneWidget);
      expect(find.text('Step 1'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Step 0'), findsNothing);
      expect(find.text('Step 1'), findsOneWidget);
    });
  });

  group('looping widgets', () {
    testWidgets('hold still when the phone asks for less motion', (tester) async {
      await pumpScreen(
        tester,
        _reduced(
          const Scaffold(
            body: Column(
              children: [
                RouteArc(width: 96, height: 48),
                Shimmer(child: SkeletonRow()),
                OrbitBorder(child: Text('Customs check')),
                SplitFlap(code: 'NRT'),
                BagGlyph(color: Color(0xFF7CC4FF), wobble: true),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
