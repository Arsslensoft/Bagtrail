import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../ui/ui.dart';
import '../luggage/item_details_sheet.dart';
import 'airlines.dart';
import 'bag_allowance.dart';
import 'format.dart';
import 'rules.dart';
import 'weights.dart';

/// Opens everything about the bag's weight and what security allows in it.
/// Each opening starts from what is saved.
Future<void> showAllowanceSheet(BuildContext context, {required String luggageId}) =>
    showAppSheet<void>(context, (_) => AllowanceSheet(luggageId: luggageId));

/// `23,5` → 23.5; null when empty; NaN for anything that is not a sensible bag weight.
double? parseKg(String text) {
  final trimmed = text.trim().replaceFirst(',', '.');
  if (trimmed.isEmpty) return null;
  final value = double.tryParse(trimmed);
  return value != null && value.isFinite && value > 0 && value <= 100 ? (value * 10).round() / 10 : double.nan;
}

const _classLabels = {
  CabinClass.economy: 'Economy',
  CabinClass.premium: 'Premium economy',
  CabinClass.business: 'Business',
  CabinClass.first: 'First',
};

/// `23` as a field shows it, `3.6` with its decimal.
String _kgText(double? kg) => kg == null ? '' : (kg == kg.roundToDouble() ? kg.round().toString() : kg.toString());

/// Everything about the bag's weight and what security allows in it, with
/// the numbers the traveller can correct: how it flies, its limit from the
/// ticket and the empty bag's weight. The limits are kept as they are left;
/// one that can't be read is dropped.
class AllowanceSheet extends ConsumerStatefulWidget {
  const AllowanceSheet({super.key, required this.luggageId});

  final String luggageId;

  @override
  ConsumerState<AllowanceSheet> createState() => _AllowanceSheetState();
}

class _AllowanceSheetState extends ConsumerState<AllowanceSheet> {
  late final Luggage? _opened = ref.read(luggageProvider(widget.luggageId));
  late final _limit = TextEditingController(text: _kgText(_opened?.allowanceKg));
  late final _empty = TextEditingController(text: _kgText(_opened?.emptyWeightKg));
  final _limitFocus = FocusNode();
  final _emptyFocus = FocusNode();
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _limit.addListener(_changed);
    _empty.addListener(_changed);
    _limitFocus.addListener(() {
      if (!_limitFocus.hasFocus) _commitLimit();
    });
    _emptyFocus.addListener(() {
      if (!_emptyFocus.hasFocus) _commitEmpty();
    });
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _limit.dispose();
    _empty.dispose();
    _limitFocus.dispose();
    _emptyFocus.dispose();
    super.dispose();
  }

  TripsRepository get _repository => ref.read(tripsRepositoryProvider);
  Luggage? get _luggage => _repository.luggageById(widget.luggageId);

  void _commitLimit() {
    final kg = parseKg(_limit.text);
    final luggage = _luggage;
    if (luggage == null || (kg != null && kg.isNaN) || kg == luggage.allowanceKg) return;
    _repository.setAllowanceKg(widget.luggageId, kg);
  }

  void _commitEmpty() {
    final kg = parseKg(_empty.text);
    final luggage = _luggage;
    if (luggage == null || (kg != null && kg.isNaN) || kg == luggage.emptyWeightKg) return;
    _repository.setEmptyWeightKg(widget.luggageId, kg);
  }

  void _onLeave() {
    if (_left) return;
    _left = true;
    _commitLimit();
    _commitEmpty();
  }

  @override
  Widget build(BuildContext context) {
    final check = ref.watch(bagAllowanceProvider(widget.luggageId));
    final luggage = ref.watch(luggageProvider(widget.luggageId)) ?? _opened;
    if (check == null || luggage == null) {
      return AppSheet(title: 'Weight and rules', icon: Icons.scale_outlined, onClose: () => Navigator.of(context).maybePop());
    }
    final c = context.c;
    final t = context.t;
    final allowance = check.allowance;
    final weight = check.weight;
    final kind = allowance.kind ?? LuggageKind.checked;
    final limitKg = parseKg(_limit.text);
    final emptyKg = parseKg(_empty.text);
    final typicalLimit = kind == LuggageKind.checked
        ? checkedLimitKg(allowance.rules, allowance.cabinClass)
        : cabinLimitKg(allowance.rules, allowance.cabinClass);
    final limit = allowance.limitKg;
    final ratio = limit != null && limit > 0 ? weight.totalKg / limit : 0.0;
    final airline = allowance.airlineName ?? (allowance.airlineCode != null ? 'Airline ${allowance.airlineCode}' : null);
    // The airline's own limits are on file.
    final listed = !identical(allowance.rules, typicalRules);
    final estimatedUnits = weight.totalUnits - weight.enteredUnits;
    final rules = allowance.rules;
    final cabinLimit = cabinLimitKg(rules, allowance.cabinClass);

    final status = limit != null
        ? weight.totalKg > limit
              ? '${formatKg(((weight.totalKg - limit) * 10).round() / 10)} over the ${formatKg(limit)} limit'
              : '${formatKg(((limit - weight.totalKg) * 10).round() / 10)} left of ${formatKg(limit)}'
        : 'No weight limit for this bag';
    final breakdown =
        'Items ${formatKg(weight.itemsKg)} + empty bag ${formatKg(weight.emptyKg)}${weight.emptyAssumed ? ' (assumed)' : ''}. '
        '${weight.totalUnits == 0
            ? 'Nothing packed yet.'
            : estimatedUnits == 0
            ? 'Every item was weighed.'
            : '$estimatedUnits of ${weight.totalUnits} items are estimates; weigh the heavy ones for a better total.'}';

    InputDecoration kgField(String label, {required String hint, required String helper, required bool invalid}) => InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: invalid ? null : helper,
      helperMaxLines: 2,
      errorText: invalid ? 'Kilograms, up to 100.' : null,
      errorMaxLines: 2,
      suffixText: 'kg',
      suffixStyle: t.mono(size: 14, weight: FontWeight.w500, color: c.text3),
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onLeave();
      },
      child: AppSheet(
        title: 'Weight and rules',
        subtitle: luggage.name,
        icon: Icons.scale_outlined,
        onClose: () => Navigator.of(context).maybePop(),
        actions: [AppButton(label: 'Done', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop())],
        children: [
          SegmentedControl<LuggageKind>(
            semanticLabel: 'How this bag flies',
            value: kind,
            onChanged: (value) => _repository.setBagKind(widget.luggageId, value),
            options: const [
              SegmentOption(LuggageKind.checked, 'Checked', icon: Icons.luggage_outlined),
              SegmentOption(LuggageKind.cabin, 'Cabin', icon: Icons.work_outline_rounded),
            ],
          ),
          const SizedBox(height: 22),
          _WeightDial(totalKg: weight.totalKg, limitKg: limit, ratio: ratio),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: Motion.medium,
            child: Text(
              status,
              key: ValueKey(status),
              textAlign: TextAlign.center,
              style: t.bodyStrong.copyWith(color: limit != null && weight.totalKg > limit ? c.danger : c.text2),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            breakdown,
            textAlign: TextAlign.center,
            style: t.small.copyWith(color: c.text3),
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _limit,
                  focusNode: _limitFocus,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  style: t.mono(size: 16, weight: FontWeight.w500),
                  decoration: kgField(
                    'Weight limit',
                    hint: typicalLimit != null ? _kgText(typicalLimit) : 'None',
                    helper: 'From your ticket, if it differs.',
                    invalid: limitKg != null && limitKg.isNaN,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _empty,
                  focusNode: _emptyFocus,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.done,
                  style: t.mono(size: 16, weight: FontWeight.w500),
                  decoration: kgField(
                    'Empty bag',
                    hint: _kgText(typicalEmptyKg[kind]),
                    helper: 'Weigh it empty once.',
                    invalid: emptyKg != null && emptyKg.isNaN,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.flight_rounded, size: 16, color: c.text3),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        airline != null && listed
                            ? '$airline · ${_classLabels[allowance.cabinClass]}'
                            : airline != null
                            ? '$airline: limits not on file'
                            : 'Airline not known yet',
                        style: t.smallStrong,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  listed
                      ? 'Checked bags up to ${formatKg(checkedLimitKg(rules, allowance.cabinClass))} each. Cabin bag '
                            '${cabinLimit == null ? 'with no weight limit' : 'up to ${formatKg(cabinLimit)}'}, ${rules.cabinSize}.'
                      : 'Using the most common limits: ${formatKg(rules.checkedKg.economy)} per checked bag, '
                            '${formatKg(rules.cabinKg ?? 0)} and ${rules.cabinSize} for the cabin bag. '
                            "Scan the boarding pass on the bag's Tag & pass tab to use the airline's.",
                  style: t.small.copyWith(color: c.text2),
                ),
                if (listed && rules.note != null) ...[
                  const SizedBox(height: 4),
                  Text(rules.note!, style: t.small.copyWith(color: c.text2)),
                ],
                const SizedBox(height: 6),
                Text(
                  'Typical limits for standard fares, compiled in $rulesCompiledOn. Airlines change them, and fares and routes differ, so check your booking.',
                  style: t.caption.copyWith(color: c.text3),
                ),
              ],
            ),
          ),
          if (check.findings.isNotEmpty) ...[
            const SectionHeader(title: 'Security and airline rules', padding: EdgeInsets.fromLTRB(2, 24, 2, 10)),
            for (final (i, finding) in check.findings.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              Rise(
                key: ValueKey(finding.id),
                index: i,
                child: Notice(
                  tone: switch (finding.level) {
                    RuleLevel.error => NoticeTone.error,
                    RuleLevel.warning => NoticeTone.warning,
                    RuleLevel.info => NoticeTone.info,
                  },
                  title: finding.title,
                  message: finding.detail,
                ),
              ),
            ],
          ],
          if (weight.items.isNotEmpty) ...[
            const SectionHeader(title: 'Heaviest items', padding: EdgeInsets.fromLTRB(2, 24, 2, 6)),
            for (final line in weight.items.take(6)) _HeavyItem(line: line, onOpen: _openItem, heaviest: weight.items.first.lineGrams),
          ],
        ],
      ),
    );
  }

  /// Commits what was typed first, so it isn't lost when the item opens over the sheet.
  void _openItem(String productId) {
    _commitLimit();
    _commitEmpty();
    showItemDetailsSheet(context, luggageId: widget.luggageId, productId: productId);
  }
}

/// One of the heaviest items, with how much it weighs and a bar against the
/// heaviest; opens the item to enter its real weight.
class _HeavyItem extends StatelessWidget {
  const _HeavyItem({required this.line, required this.onOpen, required this.heaviest});

  final BagWeightLine line;
  final ValueChanged<String> onOpen;
  final double heaviest;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final product = line.product;
    final entered = line.weight.source == WeightSource.entered;
    final grams = formatGrams(line.lineGrams);
    return Semantics(
      container: true,
      button: true,
      label: '${product.name}, ${entered ? '' : 'about '}$grams. Enter its weight',
      onTap: () => onOpen(product.id),
      excludeSemantics: true,
      child: Pressable(
        onTap: () => onOpen(product.id),
        scale: 0.985,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: product.name,
                          children: [
                            if (product.quantity > 1)
                              TextSpan(
                                text: ' ×${product.quantity}',
                                style: TextStyle(color: c.text3),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.small.copyWith(color: c.text),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${entered ? '' : '≈ '}$grams',
                      style: t.mono(size: 13, weight: FontWeight.w500, color: entered ? c.text : c.text3),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: c.text3),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: ProgressBar(value: heaviest > 0 ? line.lineGrams / heaviest : 0, height: 3, color: entered ? c.accent : c.text3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bag's weight on a dial against its limit: the arc fills to the share
/// used, amber past 90% and red over, as the weight counts up in the middle.
/// Without a limit, just the weight.
class _WeightDial extends StatelessWidget {
  const _WeightDial({required this.totalKg, required this.limitKg, required this.ratio});

  final double totalKg;
  final double? limitKg;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final weight = CountUp(
      value: totalKg,
      format: (kg) => '≈ ${formatKg((kg * 10).round() / 10)}',
      style: t.title.copyWith(fontSize: 30, letterSpacing: -0.6, fontFeatures: const [FontFeature.tabularFigures()]),
    );
    final limit = limitKg;
    if (limit == null) return Center(child: weight);
    final tone = loadTone(ratio, c);
    final reduced = Motion.reduced(context);
    return Semantics(
      container: true,
      label: 'Share of the weight limit used',
      value: '${(ratio * 100).round()}% of ${formatKg(limit)}',
      excludeSemantics: true,
      child: Center(
        child: SizedBox(
          width: 240,
          height: 190,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: ratio.clamp(0.0, 1.0)),
            duration: reduced ? Duration.zero : const Duration(milliseconds: 1100),
            curve: Motion.out,
            builder: (context, shown, child) => CustomPaint(
              painter: _DialPainter(value: shown, track: c.surface3, fill: tone, tick: c.ink.withValues(alpha: 0.18), over: ratio > 1),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: 72),
              child: Column(
                children: [
                  weight,
                  Text('of ${formatKg(limit)}', style: t.small.copyWith(color: c.text3)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.value, required this.track, required this.fill, required this.tick, required this.over});

  /// 0 to 1, the share of the arc filled.
  final double value;
  final Color track;
  final Color fill;
  final Color tick;
  final bool over;

  /// The arc runs from the lower left, over the top, to the lower right.
  static const _start = math.pi * 0.8;
  static const _sweep = math.pi * 1.4;
  static const _stroke = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    // As large as fits: the arc's ends dip below the centre by sin(36°) of the radius.
    final radius = math.min((size.width - _stroke) / 2, (size.height - _stroke) / (1 + math.sin(math.pi * 0.2)));
    final centre = Offset(size.width / 2, _stroke / 2 + radius);
    final rect = Rect.fromCircle(center: centre, radius: radius);
    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, _start, _sweep, false, arc(track));

    // Ticks every quarter, inside the arc.
    final tickPaint = Paint()
      ..color = tick
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i <= 4; i++) {
      final angle = _start + _sweep * i / 4;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(centre + direction * (radius - 14), centre + direction * (radius - 20), tickPaint);
    }

    if (value <= 0) return;
    final sweep = _sweep * value;
    // A soft glow under the filled part, brighter when over the limit.
    canvas.drawArc(
      rect,
      _start,
      sweep,
      false,
      arc(fill.withValues(alpha: over ? 0.4 : 0.25))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawArc(rect, _start, sweep, false, arc(fill));
    // The needle's end: a dot where the fill stops.
    final end = _start + sweep;
    canvas.drawCircle(centre + Offset(math.cos(end), math.sin(end)) * radius, _stroke / 2 + 2, Paint()..color = fill);
    canvas.drawCircle(
      centre + Offset(math.cos(end), math.sin(end)) * radius,
      _stroke / 2 - 2.5,
      Paint()..color = track.withValues(alpha: 1),
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.value != value || old.track != track || old.fill != fill || old.tick != tick || old.over != over;
}
