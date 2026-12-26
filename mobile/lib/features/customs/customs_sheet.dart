import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../ui/ui.dart';
import 'advisor.dart';
import 'checklist.dart';
import 'customs_flow.dart';
import 'duty_free_card.dart';

/// The customs check of a trip, as a sheet over the trip page: the item
/// names ticking past while it analyses, then what to do before landing,
/// grouped by severity, to tick off, with the duty-free allowance and the
/// official sources behind it.
///
/// It shows [customsFlowProvider]; the card that opens it runs the check.
class CustomsSheet extends ConsumerWidget {
  const CustomsSheet({super.key, required this.tripId, required this.onRerun});

  final String tripId;
  final VoidCallback onRerun;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(customsFlowProvider(tripId));
    final destination = ref.watch(customsDestinationProvider(tripId)).label;
    final luggages = ref.watch(tripLuggagesProvider(tripId));
    final products = tripProducts(luggages);
    final analysis = flow.analysis;
    final analyzing = flow.analyzing || analysis == null;
    return AppSheet(
      title: 'Customs check',
      subtitle: destination == null ? null : 'Arriving $destination',
      icon: Icons.auto_awesome_rounded,
      children: [
        AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.out,
          switchOutCurve: Motion.exit,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: analyzing
              ? _Analyzing(
                  key: const ValueKey('analyzing'),
                  productNames: [for (final p in products) p.name],
                  destination: destination,
                  bagCount: luggages.length,
                  itemCount: itemTotal(products),
                )
              : _Results(key: ValueKey(analysis.generatedAt), tripId: tripId, analysis: analysis, onRerun: onRerun),
        ),
      ],
    );
  }
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// The analysis at work: a turning ring, each item's name ticking past and
/// the steps checking off.
class _Analyzing extends StatefulWidget {
  const _Analyzing({super.key, required this.productNames, required this.destination, required this.bagCount, required this.itemCount});

  final List<String> productNames;
  final String? destination;
  final int bagCount;
  final int itemCount;

  @override
  State<_Analyzing> createState() => _AnalyzingState();
}

class _AnalyzingState extends State<_Analyzing> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  late final AnimationController _drift = AnimationController(vsync: this, duration: const Duration(seconds: 9));
  late final Timer _ticker;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 190), (_) => setState(() => _tick++));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _spin.stop();
      _drift.stop();
    } else {
      if (!_spin.isAnimating) _spin.repeat();
      if (!_drift.isAnimating) _drift.repeat();
    }
  }

  @override
  void dispose() {
    _ticker.cancel();
    _spin.dispose();
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final reduced = Motion.reduced(context);
    final steps = [
      'Destination rules · ${widget.destination ?? 'unknown'}',
      'Border agency',
      'Inventory · ${_plural(widget.bagCount, 'bag')}, ${_plural(widget.itemCount, 'item')}',
    ];
    final stepsDone = math.min(steps.length, _tick ~/ 2);
    final names = widget.productNames;
    final current = names.isEmpty ? null : names[_tick % names.length];
    final reviewing = 'Reviewing ${_plural(widget.itemCount, 'item')}';

    return Semantics(
      container: true,
      liveRegion: true,
      label: reviewing,
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: 120,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_spin, _drift]),
                  builder: (context, child) => CustomPaint(
                    painter: _RingPainter(spin: _spin.value, drift: _drift.value, accent: c.accent, dash: c.ink.withValues(alpha: 0.18)),
                    child: Center(
                      child: Transform.scale(scale: reduced ? 1 : 1 + 0.06 * math.sin(_spin.value * 2 * math.pi), child: child),
                    ),
                  ),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent.withValues(alpha: 0.16)),
                    child: Icon(Icons.verified_user_outlined, color: c.accentText),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(reviewing, textAlign: TextAlign.center, style: t.headline),
            const SizedBox(height: 8),
            SizedBox(
              height: 20,
              child: Text(
                current == null ? 'Checking…' : 'Checking $current…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.mono(size: 13, weight: FontWeight.w500, color: c.text2),
              ),
            ),
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                width: double.infinity,
                height: 4,
                child: ColoredBox(
                  color: c.surface2,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: reduced ? Duration.zero : const Duration(milliseconds: 2400),
                    curve: Motion.inOut,
                    builder: (context, fill, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: fill,
                      child: ColoredBox(color: c.accent),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            for (final (i, label) in steps.indexed) _Step(label: label, done: i < stepsDone),
          ],
        ),
      ),
    );
  }
}

/// One step of the analysis, checking off when done.
class _Step extends StatelessWidget {
  const _Step({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          AnimatedContainer(
            duration: Motion.medium,
            width: 24,
            height: 24,
            decoration: BoxDecoration(shape: BoxShape.circle, color: done ? c.accent : c.surface3),
            child: AnimatedCheck(checked: done, size: 15, color: c.onAccent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: Motion.medium,
              style: context.t.body.copyWith(fontSize: 15, color: done ? c.text : c.text3),
              child: Text(label),
            ),
          ),
        ],
      ),
    );
  }
}

/// The analysing ring: an arc of light turning round, a dashed circle
/// drifting the other way inside it.
class _RingPainter extends CustomPainter {
  _RingPainter({required this.spin, required this.drift, required this.accent, required this.dash});

  final double spin;
  final double drift;
  final Color accent;
  final Color dash;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final ring = Rect.fromCircle(center: center, radius: radius - 1.5);
    // The `conic-gradient(transparent 0 55%, accent 85%, transparent)` of the Capacitor app.
    canvas.drawArc(
      ring,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = SweepGradient(
          colors: [accent.withValues(alpha: 0), accent.withValues(alpha: 0), accent, accent.withValues(alpha: 0)],
          stops: const [0, 0.55, 0.85, 1],
          transform: GradientRotation(spin * 2 * math.pi),
        ).createShader(ring),
    );
    final inner = radius - 14;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = dash;
    const dashes = 40;
    for (var i = 0; i < dashes; i++) {
      final start = -drift * 2 * math.pi + i * 2 * math.pi / dashes;
      canvas.drawArc(Rect.fromCircle(center: center, radius: inner), start, math.pi / dashes, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.spin != spin || old.drift != drift || old.accent != accent || old.dash != dash;
}

/// How a severity reads: its group's heading and its colours.
({String group, Color fg, Color border}) _severity(AppColors c, CustomsSeverity severity) => switch (severity) {
  CustomsSeverity.high => (group: 'Must do before landing', fg: c.danger, border: c.dangerSolid.withValues(alpha: 0.28)),
  CustomsSeverity.medium => (group: 'Worth checking', fg: c.warn, border: c.warnSolid.withValues(alpha: 0.22)),
  CustomsSeverity.low => (group: 'Good to know', fg: c.info, border: c.line),
};

/// The tone of a related item's chip, by its recommendation's severity.
String _chipTone(CustomsSeverity severity) => switch (severity) {
  CustomsSeverity.high => 'error',
  CustomsSeverity.medium => 'warning',
  CustomsSeverity.low => 'default',
};

class _Results extends ConsumerWidget {
  const _Results({super.key, required this.tripId, required this.analysis, required this.onRerun});

  final String tripId;
  final CustomsAnalysisResult analysis;
  final VoidCallback onRerun;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checklist = ref.watch(customsChecklistProvider(tripId));
    final recs = analysis.recommendations;
    final keys = checklistKeys(recs);
    final sources = analysis.sources ?? const <OfficialSource>[];
    var index = 1;
    Widget rise(Widget child) => Rise(index: index++, child: child);
    void toggle(String key, bool done) => ref.read(customsChecklistStoreProvider).setCustomsChecklistItem(tripId, key, done);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        rise(_Summary(analysis: analysis, done: keys.where((key) => checklist[key] ?? false).length)),
        if (analysis.allowance case final allowance? when allowance.status != 'domestic') ...[
          const SizedBox(height: 12),
          rise(DutyFreeCard(allowance: allowance, country: analysis.destinationLabel)),
        ],
        if (recs.isEmpty) ...[const SizedBox(height: 12), rise(const Center(child: Illustration(Ill.customs, height: 150)))],
        for (final severity in CustomsSeverity.values)
          if ([
                for (final (i, rec) in recs.indexed)
                  if (rec.severity == severity) i,
              ]
              case final group when group.isNotEmpty) ...[
            const SizedBox(height: 20),
            rise(_GroupHeading(severity: severity)),
            for (final i in group) ...[
              const SizedBox(height: 12),
              rise(
                _RecommendationCard(
                  key: ValueKey(keys[i]),
                  rec: recs[i],
                  sources: sources,
                  done: checklist[keys[i]] ?? false,
                  onToggle: (done) => toggle(keys[i], done),
                ),
              ),
            ],
          ],
        if (sources.isNotEmpty) ...[const SizedBox(height: 16), rise(_Sources(sources: sources))],
        if (analysis.notice case final notice?) ...[const SizedBox(height: 16), rise(_Disclaimer(notice))],
        const SizedBox(height: 16),
        rise(AppButton.secondary(label: 'Run again', icon: Icons.replay_rounded, large: true, expand: true, onPressed: onRerun)),
      ],
    );
  }
}

/// How many recommendations are left, what the check found and where.
class _Summary extends ConsumerWidget {
  const _Summary({required this.analysis, required this.done});

  final CustomsAnalysisResult analysis;

  /// How many of its recommendations are ticked off.
  final int done;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final recs = analysis.recommendations;
    final label = t.caption.copyWith(color: c.text3);
    final value = t.caption.copyWith(color: c.text);
    // A border agency's site that isn't a web page shows as its name alone.
    final agencyUrl = _pageUrl(analysis.borderAgencyUrl) == null ? null : analysis.borderAgencyUrl;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recs.isNotEmpty) ...[
            ConfettiBurst(
              trigger: done == recs.length ? 'done' : null,
              origin: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: CountUp(
                              value: recs.length - done,
                              style: t.mono(size: 28, weight: FontWeight.w600, color: c.text),
                            ),
                          ),
                          const TextSpan(text: ' to do'),
                        ],
                      ),
                      style: t.title.copyWith(fontSize: 28),
                    ),
                  ),
                  Text(
                    '$done/${recs.length} done',
                    style: t.mono(size: 13, weight: FontWeight.w500, color: c.text2),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ProgressBar(value: done / recs.length, semanticLabel: 'Actions done', semanticValue: '$done of ${recs.length}'),
            const SizedBox(height: 14),
          ],
          Text(analysis.summary, style: t.body.copyWith(fontSize: 15, color: c.textBody)),
          const SizedBox(height: 14),
          Table(
            columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16, bottom: 4),
                    child: Text('Destination', style: label),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(analysis.destinationLabel, style: value),
                  ),
                ],
              ),
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Text('Border agency', style: label),
                  ),
                  if (agencyUrl != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _LinkText(label: analysis.borderAgencyName, url: agencyUrl, style: value),
                    )
                  else
                    Text(analysis.borderAgencyName, style: value),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(9)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_user_outlined, size: 14, color: c.text2),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Checked on this phone',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: uiFont, fontSize: 12, fontWeight: FontWeight.w500, color: c.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading({required this.severity});

  final CustomsSeverity severity;

  @override
  Widget build(BuildContext context) {
    final look = _severity(context.c, severity);
    return Semantics(
      header: true,
      child: Row(
        children: [
          const SizedBox(width: 2),
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: look.fg, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            look.group,
            style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: look.fg, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// One thing to do, to tick off, with the reason behind it a tap away.
class _RecommendationCard extends StatefulWidget {
  const _RecommendationCard({super.key, required this.rec, required this.sources, required this.done, required this.onToggle});

  final CustomsRecommendation rec;
  final List<OfficialSource> sources;
  final bool done;
  final ValueChanged<bool> onToggle;

  @override
  State<_RecommendationCard> createState() => _RecommendationCardState();
}

class _RecommendationCardState extends State<_RecommendationCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final rec = widget.rec;
    final done = widget.done;
    final look = _severity(c, rec.severity);
    final cited = [
      for (final source in widget.sources)
        if (rec.sources?.contains(source.id) ?? false) source,
    ];

    return AnimatedOpacity(
      duration: Motion.medium,
      opacity: done ? 0.55 : 1,
      child: AnimatedContainer(
        duration: Motion.medium,
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: done ? c.ink.withValues(alpha: 0.05) : look.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedCheckbox(
              value: done,
              onChanged: widget.onToggle,
              semanticLabel: '${done ? 'Mark as not done' : 'Mark as done'}: ${rec.title}',
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: Motion.fast,
                      style: t.bodyStrong.copyWith(
                        height: 1.3,
                        decoration: done ? TextDecoration.lineThrough : TextDecoration.none,
                        decorationColor: c.text2,
                      ),
                      child: Text(rec.title),
                    ),
                    const SizedBox(height: 6),
                    Text(rec.action, style: t.small.copyWith(color: c.textBody)),
                    if (rec.relatedItems.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [for (final item in rec.relatedItems) CustomsChip(label: item, color: _chipTone(rec.severity))],
                      ),
                    ],
                    const SizedBox(height: 4),
                    _WhyButton(open: _open, onTap: () => setState(() => _open = !_open)),
                    AnimatedSize(
                      duration: Motion.medium,
                      curve: Motion.out,
                      alignment: Alignment.topCenter,
                      child: _open
                          ? Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(12)),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(rec.rationale, style: t.caption.copyWith(color: c.text2, height: 1.5)),
                                  for (final source in cited) ...[const SizedBox(height: 6), _SourceLink(source: source)],
                                ],
                              ),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhyButton extends StatelessWidget {
  const _WhyButton({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label: 'Why?',
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 40,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Why?',
                style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: c.text2),
              ),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: Motion.medium,
                curve: Motion.spring,
                child: Icon(Icons.expand_more_rounded, size: 18, color: c.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `abf.gov.au` from `https://www.abf.gov.au/…`.
String _hostname(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.isEmpty ? url : host.replaceFirst(RegExp(r'^www\.'), '');
}

/// [url] when it is a web page over https, else null. The addresses are kept
/// with the result, which another phone's backup can bring, and the phone
/// opens them outside the app, so nothing else, such as `tel:` or an app's
/// own scheme, is opened.
Uri? _pageUrl(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  return uri != null && uri.isScheme('https') && uri.host.isNotEmpty ? uri : null;
}

Future<void> _open(BuildContext context, WidgetRef ref, String url) async {
  final uri = _pageUrl(url);
  try {
    if (uri == null) throw FormatException('Not a web page', url);
    await ref.read(customsLinkOpenerProvider)(uri);
  } catch (_) {
    if (context.mounted) showAppSnack(context, "Couldn't open the page.");
  }
}

/// Text in the accent, underlined, that opens [url] outside the app.
class _LinkText extends ConsumerWidget {
  const _LinkText({required this.label, required this.url, required this.style});

  final String label;
  final String url;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Semantics(
      container: true,
      link: true,
      linkUrl: _pageUrl(url),
      label: label,
      onTap: () => _open(context, ref, url),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context, ref, url),
        child: Text(
          label,
          style: style.copyWith(
            color: c.accentText,
            decoration: TextDecoration.underline,
            decorationColor: c.accent.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
  }
}

/// An official page: its title, its site, and an arrow out of the app.
class _SourceLink extends ConsumerWidget {
  const _SourceLink({required this.source});

  final OfficialSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final host = _hostname(source.url);
    return Semantics(
      container: true,
      link: true,
      linkUrl: _pageUrl(source.url),
      label: '${source.title} · $host',
      onTap: () => _open(context, ref, source.url),
      excludeSemantics: true,
      child: Pressable(
        onTap: () => _open(context, ref, source.url),
        scale: 0.98,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: source.title,
                    style: TextStyle(
                      color: c.accentText,
                      decoration: TextDecoration.underline,
                      decorationColor: c.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  TextSpan(
                    text: ' · $host ',
                    style: TextStyle(color: c.text3),
                  ),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(Icons.open_in_new_rounded, size: 13, color: c.accentText),
                  ),
                ],
              ),
              style: const TextStyle(fontFamily: uiFont, fontSize: 13, height: 1.4),
            ),
          ),
        ),
      ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources({required this.sources});

  final List<OfficialSource> sources;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: 'Official sources',
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Official sources',
                style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: c.text2),
              ),
            ),
            const SizedBox(height: 6),
            for (final source in sources) _SourceLink(source: source),
          ],
        ),
      ),
    );
  }
}

/// The check's "guidance only" note.
class _Disclaimer extends StatelessWidget {
  const _Disclaimer(this.notice);

  final String notice;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintOver(c.warnSolid, 0.08, on: c.bg),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.warnSolid.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded, size: 17, color: c.warn),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              notice,
              style: TextStyle(fontFamily: uiFont, fontSize: 13, height: 1.5, color: c.warn),
            ),
          ),
        ],
      ),
    );
  }
}
