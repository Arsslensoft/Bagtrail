import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../ui/ui.dart';
import 'airlines.dart';
import 'allowance.dart';
import 'bag_allowance.dart';
import 'format.dart';
import 'rules.dart';

const _classLabels = {
  CabinClass.economy: 'economy',
  CabinClass.premium: 'premium economy',
  CabinClass.business: 'business',
  CabinClass.first: 'first',
};

/// `Lufthansa economy`, `Airline XY economy`, or empty when the airline is unknown.
String allowanceWhere(BagAllowance allowance) => [
  allowance.airlineName ?? (allowance.airlineCode != null ? 'Airline ${allowance.airlineCode}' : null),
  if (allowance.airlineCode != null) _classLabels[allowance.cabinClass],
].nonNulls.join(' ');

/// How many findings need the traveller's attention: the warnings and errors, not the reminders.
int problemCount(List<RuleFinding> findings) => findings.where((f) => f.level != RuleLevel.info).length;

/// The bag's estimated weight against its airline limit, and how many
/// security problems it has; [onOpen] opens the whole check. Until the
/// bag's kind is known, it asks whether it is checked or in the cabin.
class AllowanceCard extends ConsumerWidget {
  const AllowanceCard({super.key, required this.luggageId, required this.onOpen});

  final String luggageId;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(bagAllowanceProvider(luggageId));
    if (check == null) return const SizedBox.shrink();
    final Widget card;
    if (check.allowance.kind == null) {
      card = _AskKind(key: const ValueKey('kind'), luggageId: luggageId);
    } else {
      card = _Summary(key: const ValueKey('summary'), check: check, onOpen: onOpen);
    }
    return AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Motion.out,
      switchOutCurve: Motion.exit,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(sizeFactor: animation, alignment: Alignment.topCenter, child: child),
      ),
      child: card,
    );
  }
}

/// The card's frame with the scale icon and a title, named for screen readers.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.semanticLabel});

  final String title;
  final Widget child;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel ?? title,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.scale_outlined, size: 18, color: c.text3),
                const SizedBox(width: 8),
                Flexible(
                  // The section is already named after the title.
                  child: ExcludeSemantics(
                    excluding: semanticLabel == null,
                    child: Text(title, style: context.t.bodyStrong.copyWith(fontSize: 15)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

/// Asks how the bag flies, which decides the limits and rules that apply.
class _AskKind extends ConsumerWidget {
  const _AskKind({super.key, required this.luggageId});

  final String luggageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void choose(LuggageKind kind) => ref.read(tripsRepositoryProvider).setBagKind(luggageId, kind);
    return _Section(
      title: 'Checked or cabin bag?',
      semanticLabel: 'Weight and rules',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Say how it flies to check it against the airline's weight limit, the 100 ml rule and the battery rules.",
            style: context.t.small.copyWith(color: context.c.text2),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: AppButton.secondary(
                  label: 'Checked',
                  icon: Icons.luggage_outlined,
                  expand: true,
                  onPressed: () => choose(LuggageKind.checked),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton.secondary(
                  label: 'Cabin',
                  icon: Icons.work_outline_rounded,
                  expand: true,
                  onPressed: () => choose(LuggageKind.cabin),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The weight against the limit, the problems to check, and where the limit comes from.
class _Summary extends StatelessWidget {
  const _Summary({super.key, required this.check, required this.onOpen});

  final BagAllowanceCheck check;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final allowance = check.allowance;
    final weight = check.weight;
    final limit = allowance.limitKg;
    final ratio = limit != null && limit > 0 ? weight.totalKg / limit : 0.0;
    final problems = problemCount(check.findings);
    final where = allowanceWhere(allowance);
    final label =
        'Weight and rules: about ${formatKg(weight.totalKg)}'
        '${limit != null ? ' of ${formatKg(limit)}' : ''}'
        '${problems > 0 ? ', $problems to check' : ''}';
    final line = [
      allowance.kind == LuggageKind.checked ? 'Checked bag' : 'Cabin bag',
      if (where.isNotEmpty) where,
      allowance.source == AllowanceSource.yours ? 'your limit' : 'typical limit',
    ].join(' · ');

    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onOpen,
      excludeSemantics: true,
      child: AppCard(
        onTap: onOpen,
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.scale_outlined, size: 18, color: c.text3),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      CountUp(
                        value: weight.totalKg,
                        format: (kg) => '≈ ${formatKg((kg * 10).round() / 10)}',
                        style: t.bodyStrong.copyWith(fontSize: 15, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      Text(
                        limit != null
                            ? ' of ${formatKg(limit)}'
                            : allowance.noWeightLimit
                            ? ' · no weight limit'
                            : '',
                        style: t.body.copyWith(fontSize: 15, fontWeight: FontWeight.w500, color: c.text2, height: 1.4),
                      ),
                    ],
                  ),
                ),
                if (problems > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.tintOver(c.dangerSolid, 0.14), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      '$problems to check',
                      style: TextStyle(fontFamily: uiFont, fontSize: 12, fontWeight: FontWeight.w700, color: c.danger, height: 1),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, color: c.text3),
              ],
            ),
            if (limit != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ProgressBar(value: ratio, color: loadTone(ratio, c)),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              line,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.small.copyWith(color: c.text3),
            ),
          ],
        ),
      ),
    );
  }
}
