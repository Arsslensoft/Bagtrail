import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Renders every shared widget to PNG, in dark and light, for looking at
/// the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/ui_kit_test.dart
void main() {
  setUpAll(loadAppFonts);

  const tall = Size(393, 1240);
  final hues = [for (final hue in luggageColors) hexColor(hue.hex)];

  for (final brightness in Brightness.values) {
    final name = brightness.name;

    _shot('ui kit: departure board, $name', (tester) async {
      usePhoneScreen(tester, size: tall);
      await pumpScreen(
        tester,
        brightness: brightness,
        _Board(title: 'Departure board', glow: hues[4], children: _departures(hues)),
      );
      // Far enough into a flight that the looping plane is mid-route once the screenshot settles.
      await tester.pump(const Duration(milliseconds: 1500));
      await takeScreenshot(tester, 'ui_kit_departures_$name');
    });

    _shot('ui kit: controls, $name', (tester) async {
      usePhoneScreen(tester, size: tall);
      await pumpScreen(
        tester,
        brightness: brightness,
        const _Board(title: 'Controls', children: [_Controls()]),
      );
      await takeScreenshot(tester, 'ui_kit_controls_$name');
    });

    _shot('ui kit: cards, $name', (tester) async {
      usePhoneScreen(tester, size: const Size(393, 1760));
      await pumpScreen(
        tester,
        brightness: brightness,
        _Board(title: 'Cards', children: _cards()),
      );
      await takeScreenshot(tester, 'ui_kit_cards_$name');
    });

    _shot('ui kit: actions, $name', (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        _Board(title: 'Actions', children: _actions(hues)),
      );
      await settleForScreenshot(tester);
      // Swipe the first row open, then show an undo and a burst of confetti.
      await tester.timedDrag(find.text('Sunscreen'), const Offset(-180, 0), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('Sunscreen'));
      showUndoSnack(context, 'Removed Toothpaste', onUndo: () {});
      await tester.pump(const Duration(milliseconds: 600));
      celebrate(context, origin: const Offset(196, 520));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/ui_kit_actions_$name.png'));
      await tester.pumpAndSettle();
    });

    _shot('ui kit: menu and confirm, $name', (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        _Board(title: 'Menus', children: _actions(hues)),
      );
      await settleForScreenshot(tester);
      await tester.tap(find.byTooltip('List options'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/ui_kit_menu_$name.png'));
      await tester.tap(find.text('Clear the list'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/ui_kit_confirm_$name.png'));
    });
  }
}

/// A screenshot test, with real soft shadows: tests draw them as solid
/// blocks unless told otherwise.
void _shot(String description, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(description, skip: !screenshotsEnabled, (tester) async {
      debugDisableShadows = false;
      try {
        await body(tester);
      } finally {
        debugDisableShadows = true;
      }
    });

/// A page of specimens under a heading.
class _Board extends StatelessWidget {
  const _Board({required this.title, required this.children, this.glow});

  final String title;
  final List<Widget> children;
  final Color? glow;

  @override
  Widget build(BuildContext context) => AppPage(
    title: title,
    eyebrow: Text('UI KIT', style: context.t.eyebrow()),
    glow: glow ?? context.c.accent,
    onBack: () {},
    children: children,
  );
}

Widget _label(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
  child: Text(text.toUpperCase(), style: context.t.eyebrow()),
);

List<Widget> _departures(List<Color> hues) => [
  Builder(builder: (context) => _label(context, 'Next departure')),
  AppCard(
    elevated: true,
    padding: EdgeInsets.zero,
    radius: 26,
    child: Builder(
      builder: (context) {
        final c = context.c;
        final t = context.t;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('NEXT DEPARTURE', style: t.eyebrow(color: c.text3)),
                      const SizedBox(width: 8),
                      const Pill(label: 'Outgoing', icon: Icons.flight_takeoff_rounded),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('Tokyo in spring', style: t.headline),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: _Endpoint(code: 'LIS', city: 'Lisbon', time: '07:40', delay: const Duration(milliseconds: 260)),
                      ),
                      const Padding(padding: EdgeInsets.only(bottom: 36), child: RouteArc(width: 96, height: 48)),
                      Expanded(
                        child: _Endpoint(code: 'NRT', city: 'Tokyo', time: '09:15', delay: const Duration(milliseconds: 470), end: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
            const Perforation(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Departs in', style: t.caption.copyWith(color: c.text3)),
                        Countdown(target: testNow.add(const Duration(days: 2, hours: 4, minutes: 17, seconds: 8))),
                        const SizedBox(height: 4),
                        Text(
                          'TP 1234 · Sat 17 Oct',
                          style: t.mono(size: 12, weight: FontWeight.w500, color: c.text2),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      HueStack(colors: hues.take(3).toList()),
                      const SizedBox(height: 6),
                      Text('3 bags · 41 items', style: t.caption),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  ),
  Builder(builder: (context) => _label(context, 'Trip header')),
  SizedBox(
    height: 150,
    child: Stack(
      children: [
        const Positioned.fill(child: DotGrid()),
        Builder(
          builder: (context) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: _Endpoint(code: 'LIS', city: 'Lisbon', time: '07:40', size: FlapSize.lg, delay: Duration(milliseconds: 200)),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: Column(
                  children: [
                    const RouteArc(width: 112, height: 52, mode: RouteArcMode.once),
                    Text(
                      '14h 35m',
                      style: context.t.mono(size: 12, weight: FontWeight.w500, color: context.c.text3),
                    ),
                  ],
                ),
              ),
              const Expanded(
                child: _Endpoint(
                  code: 'NRT',
                  city: 'Tokyo',
                  time: '09:15',
                  size: FlapSize.lg,
                  delay: Duration(milliseconds: 410),
                  end: true,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ),
  const SizedBox(height: 18),
  const Row(
    children: [
      Expanded(child: StatTile(value: 3, label: 'Bags')),
      SizedBox(width: 10),
      Expanded(child: StatTile(value: 41, label: 'Items')),
      SizedBox(width: 10),
      Expanded(child: StatTile(value: 2, label: 'Declare', danger: true)),
    ],
  ),
  const SizedBox(height: 12),
  const Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      StatPill(value: 12, label: 'products'),
      StatPill(value: 19, label: 'items'),
      StatPill(value: 2, label: 'to declare', danger: true),
    ],
  ),
  Builder(builder: (context) => _label(context, 'Bags')),
  Wrap(
    spacing: 14,
    runSpacing: 14,
    children: [
      for (final (i, hue) in hues.indexed)
        Container(
          width: 76,
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: hue.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
          child: BagGlyph(
            color: hue,
            size: 44,
            wobble: true,
            delay: Duration(milliseconds: 60 * i),
          ),
        ),
    ],
  ),
  Builder(builder: (context) => _label(context, 'Boarding pass')),
  Builder(
    builder: (context) {
      final t = context.t;
      final c = context.c;
      Widget field(String label, String value, {bool accent = false}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.eyebrow(color: c.text3).copyWith(fontSize: 10)),
          const SizedBox(height: 2),
          Text(value, style: t.mono(size: 15, color: accent ? c.accentText : c.text)),
        ],
      );
      return AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Row(
                children: [
                  const SplitFlap(code: 'YUL', size: FlapSize.sm),
                  const SizedBox(width: 10),
                  Expanded(child: Divider(color: c.ink.withValues(alpha: 0.18))),
                  Transform.rotate(angle: 1.5708, child: Icon(Icons.flight_rounded, color: c.accent, size: 20)),
                  Expanded(child: Divider(color: c.ink.withValues(alpha: 0.18))),
                  const SizedBox(width: 10),
                  const SplitFlap(code: 'FRA', size: FlapSize.sm, delay: Duration(milliseconds: 210)),
                ],
              ),
            ),
            const Perforation(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
              child: Row(
                children: [
                  Expanded(child: field('FLIGHT', 'AC 834')),
                  Expanded(child: field('SEAT', '001A', accent: true)),
                  Expanded(child: field('PNR', 'ABC123')),
                ],
              ),
            ),
          ],
        ),
      );
    },
  ),
];

class _Endpoint extends StatelessWidget {
  const _Endpoint({
    required this.code,
    required this.city,
    required this.time,
    this.delay = Duration.zero,
    this.end = false,
    this.size = FlapSize.md,
  });

  final String code;
  final String city;
  final String time;
  final Duration delay;
  final bool end;
  final FlapSize size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      SplitFlap(code: code, size: size, delay: delay),
      const SizedBox(height: 8),
      Text(city, style: context.t.small),
      Text(time, style: context.t.mono(size: size == FlapSize.lg ? 18 : 15)),
    ],
  );
}

class _Controls extends StatefulWidget {
  const _Controls();

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  String _hue = luggageColors[3].hex;
  bool _bought = true;
  bool _reminders = true;
  int _segment = 0;
  String _filter = 'all';
  final Set<String> _packed = {'Passport', 'Charger'};

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, 'Chips'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ToggleChip(
              selected: _bought,
              onTap: () => setState(() => _bought = !_bought),
              label: 'Bought on the trip',
              icon: Icons.shopping_bag_outlined,
            ),
            ToggleChip(selected: false, onTap: () {}, label: 'Gift', icon: Icons.redeem_outlined),
            for (final (id, label, count) in [('all', 'All', 12), ('declare', 'Declare', 2), ('medicine', 'Medication Check', 1)])
              ToggleChip(
                selected: _filter == id,
                onTap: () => setState(() => _filter = id),
                label: label,
                count: count,
                style: ToggleChipStyle.solid,
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            CustomsChip(label: 'Declare', color: 'error'),
            CustomsChip(label: 'Medication Check', color: 'warning'),
            CustomsChip(label: 'Duty free', color: 'info'),
            CustomsChip(label: 'Food', color: 'default'),
          ],
        ),
        _label(context, 'Colour'),
        ColorSwatches(value: _hue, onChanged: (hue) => setState(() => _hue = hue)),
        _label(context, 'Switches'),
        SegmentedControl<int>(
          options: const [SegmentOption(0, 'Items'), SegmentOption(1, 'Tag & pass')],
          value: _segment,
          onChanged: (value) => setState(() => _segment = value),
        ),
        const SizedBox(height: 8),
        SwitchRow(
          title: 'Departure reminders',
          subtitle: 'The evening before you fly',
          icon: Icons.notifications_outlined,
          value: _reminders,
          onChanged: (value) => setState(() => _reminders = value),
        ),
        const SizedBox(height: 8),
        const SearchField(hint: 'Search bags...'),
        _label(context, 'Packing'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Column(
            children: [
              for (final item in ['Passport', 'Charger', 'Sunscreen'])
                Row(
                  children: [
                    AnimatedCheckbox(
                      value: _packed.contains(item),
                      semanticLabel: 'Packed $item',
                      onChanged: (on) => setState(() => on ? _packed.add(item) : _packed.remove(item)),
                    ),
                    Expanded(
                      child: Text(item, style: context.t.body.copyWith(color: _packed.contains(item) ? c.text3 : c.text)),
                    ),
                    if (_packed.contains(item)) Text('In Carry-on', style: context.t.caption.copyWith(color: c.text3)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const ProgressRing(value: 0.3, size: 72, child: Icon(Icons.luggage_outlined)),
            const SizedBox(width: 16),
            ProgressRing.count(done: 7, total: 12, semanticLabel: 'Items packed'),
            const SizedBox(width: 16),
            ProgressRing.count(done: 12, total: 12, semanticLabel: 'Items packed'),
            const SizedBox(width: 16),
            const AnimatedCheck(checked: true, size: 40),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('7/12', style: context.t.mono(size: 26)),
            const Spacer(),
            Text('5 to pack', style: context.t.small),
          ],
        ),
        const SizedBox(height: 8),
        const ProgressBar(value: 7 / 12, semanticLabel: 'Items packed'),
        const SizedBox(height: 10),
        ProgressBar(value: 0.92, color: c.warnSolid),
        const SizedBox(height: 18),
        const StepProgress(labels: ['Bags', 'Photos', 'Details', 'Seal'], current: 1),
      ],
    );
  }
}

List<Widget> _cards() => [
  Builder(builder: (context) => _label(context, 'Trip tools')),
  LinkCard(icon: Icons.checklist_rounded, title: 'Packing list', status: '7 of 12 packed', onTap: () {}),
  const SizedBox(height: 10),
  LinkCard(icon: Icons.fact_check_outlined, title: 'Return check', status: 'Lisbon: 2 items not packed yet', warn: true, onTap: () {}),
  const ToolHeader(icon: Icons.checklist_rounded, title: 'Packing list', subtitle: 'Tokyo in spring'),
  const SizedBox(height: 18),
  Builder(
    builder: (context) => OrbitBorder(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: context.c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(13)),
                child: Icon(Icons.auto_awesome_rounded, color: context.c.accent),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Customs check', style: context.t.bodyStrong),
                  Text('Arriving in Tokyo', style: context.t.small),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              CustomsChip(label: 'Declare', color: 'error', count: 2),
              CustomsChip(label: 'Medication Check', color: 'warning', count: 1),
            ],
          ),
          const SizedBox(height: 14),
          AppButton.secondary(label: 'Review 3 actions', icon: Icons.arrow_forward_rounded, expand: true, onPressed: () {}),
        ],
      ),
    ),
  ),
  Builder(builder: (context) => _label(context, 'Notices')),
  const Notice(message: 'No bags match your search.'),
  const SizedBox(height: 8),
  const Notice(tone: NoticeTone.success, title: 'All packed', message: 'Everything from Lisbon is in a bag.'),
  const SizedBox(height: 8),
  Notice(
    tone: NoticeTone.warning,
    title: 'Report within 7 days',
    message: 'Damaged bags must be reported to the airline by 22 Oct.',
    actionLabel: 'Open claim pack',
    onAction: () {},
  ),
  const SizedBox(height: 8),
  Notice(tone: NoticeTone.error, message: 'The export failed. Try again.', onClose: () {}),
  Builder(builder: (context) => _label(context, 'Empty and loading')),
  Row(
    children: [
      Expanded(
        child: AddTile(label: 'New bag', onTap: () {}, minHeight: 150),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Shimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [SkeletonBox(height: 90, radius: 18), SizedBox(height: 12), SkeletonLines(lines: 2)],
          ),
        ),
      ),
    ],
  ),
  const SizedBox(height: 12),
  const Shimmer(child: SkeletonRow()),
];

List<Widget> _actions(List<Color> hues) => [
  Builder(builder: (context) => _label(context, 'Swipe a row')),
  for (final (i, item) in ['Sunscreen', 'Toothpaste'].indexed) ...[
    SwipeActions(
      label: item,
      radius: 18,
      actions: [
        AppAction(label: 'Put in Carry-on', icon: Icons.luggage_outlined, onSelect: () {}),
        AppAction(label: 'Remove from list', icon: Icons.delete_outline_rounded, onSelect: () {}, danger: true),
      ],
      child: Builder(
        builder: (context) => Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: context.c.surface,
            border: Border.all(color: context.c.line),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              AnimatedCheckbox(value: i == 1, onChanged: (_) {}, semanticLabel: 'Packed $item'),
              Expanded(child: Text(item, style: context.t.body)),
            ],
          ),
        ),
      ),
    ),
    const SizedBox(height: 10),
  ],
  Builder(builder: (context) => _label(context, 'Buttons')),
  Builder(
    builder: (context) => Row(
      children: [
        ActionButtons(
          framed: true,
          semanticLabel: 'Trip options',
          actions: [
            AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () {}),
            AppAction(label: 'Export', icon: Icons.ios_share_rounded, onSelect: () {}),
            AppAction(
              label: 'Delete',
              icon: Icons.delete_outline_rounded,
              onSelect: () {},
              confirm: const ActionConfirm(title: 'Delete trip?', message: 'Gone for good.', confirmLabel: 'Delete'),
            ),
          ],
        ),
        const Spacer(),
        ActionButtons(
          framed: true,
          semanticLabel: 'List options',
          actions: [
            AppAction(label: 'Save as template', icon: Icons.bookmark_add_outlined, onSelect: () {}),
            AppAction(label: 'Export', icon: Icons.ios_share_rounded, onSelect: () {}),
            AppAction(label: 'Share', icon: Icons.qr_code_rounded, onSelect: () {}),
            AppAction(
              label: 'Clear the list',
              icon: Icons.delete_outline_rounded,
              onSelect: () {},
              confirm: const ActionConfirm(
                title: 'Clear the list?',
                message: 'Every item comes off this packing list. Your bags stay as they are.',
                confirmLabel: 'Clear',
              ),
            ),
          ],
        ),
      ],
    ),
  ),
  Builder(builder: (context) => _label(context, 'Bag card')),
  Row(
    children: [
      Expanded(
        child: SwipeActions(
          label: 'Carry-on',
          layout: SwipeLayout.column,
          actions: [
            AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () {}),
            AppAction(label: 'Delete', icon: Icons.delete_outline_rounded, onSelect: () {}, danger: true),
          ],
          child: AppCard(
            onTap: () {},
            child: Builder(
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BagGlyph(color: hues[1], size: 52),
                  const SizedBox(height: 18),
                  Text('Carry-on', style: context.t.bodyStrong),
                  Text('12 items · 9 products', style: context.t.small),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: AddTile(label: 'New bag', onTap: () {}, minHeight: 168),
      ),
    ],
  ),
];
