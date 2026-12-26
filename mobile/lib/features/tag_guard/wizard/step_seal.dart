import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/ui.dart';
import '../../../utils/baggage_tag.dart';
import '../checks.dart';
import '../events.dart' show jsNumberString;
import '../guard_photos.dart';
import '../models.dart';
import '../seal.dart';
import '../sign.dart';
import 'wizard_shell.dart';

/// Where sealing has got: not started, fingerprinting and signing, or finished.
enum SealPhase { idle, sealing, done }

/// A last look, then the seal, signed on the phone: at home in step 4, and
/// at the desk in step 6.
class StepSeal extends StatelessWidget {
  const StepSeal({
    super.key,
    required this.bags,
    required this.warnings,
    required this.blockers,
    required this.suggestions,
    required this.seal,
    required this.phase,
    this.title = 'Check and seal',
    this.body = 'Sealing fingerprints everything below, and your phone signs that fingerprint, so any later change shows. It works without a connection, and nothing leaves your phone.',
    this.sealedBody = 'The record is frozen. Changing anything in it would change its fingerprint.',
  });

  final List<RecordedBag> bags;
  final List<GuardWarning> warnings;
  final List<String> blockers;
  final List<String> suggestions;
  final Seal? seal;
  final SealPhase phase;

  /// What the step says before sealing, and after.
  final String title;
  final String body;
  final String sealedBody;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final seal = this.seal;
    final sealed = seal != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: Motion.medium,
          child: StepIntro(key: ValueKey(sealed), title: sealed ? 'Sealed' : title, body: sealed ? sealedBody : body),
        ),
        AnimatedContainer(
          duration: Motion.slow,
          curve: Motion.out,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          decoration: BoxDecoration(
            color: sealed ? c.tintOver(c.success, 0.07) : c.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: sealed ? c.success.withValues(alpha: 0.35) : c.line),
          ),
          child: Column(
            children: [
              SealStamp(sealed: sealed, busy: phase == SealPhase.sealing),
              if (seal == null) ...[
                const SizedBox(height: 14),
                Text(phase == SealPhase.sealing ? 'Sealing…' : 'Not sealed yet', style: t.small.copyWith(color: c.text2)),
              ] else ...[
                const SizedBox(height: 16),
                Text('Fingerprint${seal.version > 1 ? ' · version ${seal.version}' : ''}', style: t.small.copyWith(color: c.text2)),
                const SizedBox(height: 10),
                SplitFlap(code: seal.sha256.substring(0, 8).toUpperCase(), size: FlapSize.sm, delay: const Duration(milliseconds: 150)),
                const SizedBox(height: 10),
                Text(shortFingerprint(seal.sha256), style: t.mono(size: 15, weight: FontWeight.w500).copyWith(letterSpacing: 0.6)),
                const SizedBox(height: 16),
                _Signature(seal: seal),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (final (i, bag) in bags.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          Rise(
            index: i,
            child: _BagSummary(bag: bag),
          ),
        ],
        if (!sealed) ...[
          for (final warning in warnings) ...[
            const SizedBox(height: 10),
            Notice(message: warning.message, tone: warning.level == WarningLevel.error ? NoticeTone.error : NoticeTone.warning),
          ],
          for (final blocker in blockers) ...[const SizedBox(height: 10), Notice(message: blocker, tone: NoticeTone.error)],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Semantics(
              container: true,
              label: 'Would make it stronger',
              explicitChildNodes: true,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('WOULD MAKE IT STRONGER', style: t.eyebrow()),
                    const SizedBox(height: 8),
                    for (final suggestion in suggestions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Icon(Icons.add_circle_outline_rounded, size: 15, color: c.text3),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(suggestion, style: t.small.copyWith(color: c.text3)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Who signed the seal, and whose clock its time is from.
class _Signature extends StatelessWidget {
  const _Signature({required this.seal});

  final Seal seal;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final color = isSigned(seal) ? c.success : c.warn;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Rise(
            index: 0,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(isSigned(seal) ? Icons.check_circle_rounded : Icons.info_outline_rounded, size: 18, color: color),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(signedLine(seal), style: t.small.copyWith(color: color)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text("The time is your phone's. Nobody else has confirmed it.", style: t.small.copyWith(color: c.text3)),
        ],
      ),
    );
  }
}

/// One bag as it goes into the seal: its photo, its tag, and what was recorded.
class _BagSummary extends StatelessWidget {
  const _BagSummary({required this.bag});

  final RecordedBag bag;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final evidence = bag.evidence;
    final photo = evidence.photos.where((p) => p.kind == PhotoKind.bag).firstOrNull;
    final tag = evidence.tagNumber ?? '';
    final photos = evidence.photos.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          if (photo != null)
            PhotoThumb(photo: photo, alt: bag.luggage.name, size: 52)
          else
            SizedBox(
              width: 52,
              child: Center(child: BagGlyph(color: hexColor(bag.luggage.color), size: 40)),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(bag.luggage.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong),
                Text(
                  tag.isNotEmpty ? formatBaggageTag(tag) : 'Stub to add',
                  style: t.mono(size: 13, weight: FontWeight.w500, color: tag.isNotEmpty ? c.text2 : c.text3),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (evidence.weightKg ?? evidence.homeWeightKg case final kg?) Pill(label: '${jsNumberString(kg)} kg', color: c.text2),
                    Pill(label: '$photos photo${photos == 1 ? '' : 's'}', color: c.text2),
                    if ((evidence.videos ?? const []).isNotEmpty) Pill(label: 'Video', color: c.text2),
                    if (evidence.closure != null) Pill(label: 'Sealed zips', color: c.text2),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The seal itself: an open lock on a tile, until the record is sealed.
/// Then a ring draws itself around it, the lock clamps shut with a thud
/// you feel, the tile turns green, a halo spreads out from it and confetti
/// flies. Opening a record that is already sealed shows it shut at once.
class SealStamp extends StatefulWidget {
  const SealStamp({super.key, required this.sealed, this.busy = false, this.size = 96});

  final bool sealed;

  /// Sealing is under way: the open lock leans in, ready.
  final bool busy;
  final double size;

  @override
  State<SealStamp> createState() => _SealStampState();
}

class _SealStampState extends State<SealStamp> with TickerProviderStateMixin {
  late final _draw = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: widget.sealed ? 1 : 0);
  late final _halo = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _clicked = false;

  /// How far through the ring the lock clicks shut.
  static const _click = 0.55;

  @override
  void initState() {
    super.initState();
    _clicked = widget.sealed;
    _draw.addListener(_onDraw);
  }

  void _onDraw() {
    if (_clicked || _draw.value < _click) return;
    _clicked = true;
    HapticFeedback.heavyImpact();
  }

  @override
  void didUpdateWidget(SealStamp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.sealed && widget.sealed) _seal();
    if (oldWidget.sealed && !widget.sealed) {
      _draw.value = 0;
      _halo.value = 0;
      _clicked = false;
    }
  }

  void _seal() {
    if (Motion.reduced(context)) {
      _draw.value = 1;
      celebrate(context);
      return;
    }
    _draw.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      _halo.forward(from: 0);
      final box = context.findRenderObject();
      final origin = box is RenderBox && box.hasSize ? box.localToGlobal(box.size.center(Offset.zero)) : null;
      celebrate(context, origin: origin);
    });
  }

  @override
  void dispose() {
    _draw.dispose();
    _halo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final size = widget.size;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: Listenable.merge([_draw, _halo]),
        builder: (context, _) {
          final drawn = _draw.value;
          final shut = drawn >= _click;
          final tone = Color.lerp(c.accent, c.success, Curves.easeOut.transform(((drawn - 0.3) / 0.5).clamp(0.0, 1.0)))!;
          // The clamp: the lock grows, tips back, overshoots and settles once it clicks shut.
          final clamp = ((drawn - _click) / (1 - _click)).clamp(0.0, 1.0);
          final bounce = shut ? math.sin(clamp * math.pi) * 0.18 * (1 - clamp) * 2.2 : 0.0;
          final tilt = shut ? -math.sin(clamp * math.pi * 2) * 0.14 * (1 - clamp) : (widget.busy ? -0.06 : 0.0);
          final halo = _halo.value;
          return SizedBox(
            width: size + 36,
            height: size + 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (halo > 0 && halo < 1)
                  Container(
                    width: size + 36 * halo,
                    height: size + 36 * halo,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(32 + 18 * halo),
                      border: Border.all(
                        color: c.success.withValues(alpha: 0.45 * (1 - halo)),
                        width: 2 + 6 * (1 - halo),
                      ),
                    ),
                  ),
                CustomPaint(
                  size: Size.square(size + 20),
                  painter: _RingPainter(progress: drawn, color: tone, track: c.line),
                ),
                Container(
                  width: size - 16,
                  height: size - 16,
                  decoration: BoxDecoration(
                    color: c.tintOver(tone, shut ? 0.18 : 0.14),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: tone.withValues(alpha: 0.3)),
                  ),
                  child: Transform.rotate(
                    angle: tilt,
                    child: Transform.scale(
                      scale: 1 + bounce,
                      child: Icon(shut ? Icons.lock_rounded : Icons.lock_open_rounded, size: 38, color: tone),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A notary's ring: a faint track, the arc drawn so far, and ticks around
/// it that appear as the arc passes them.
class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color, required this.track});

  final double progress;
  final Color color;
  final Color track;

  static const _ticks = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 4;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = track,
    );
    if (progress <= 0) return;
    final sweep = math.pi * 2 * Curves.easeInOut.transform(progress.clamp(0.0, 1.0));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    final tick = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.7);
    for (var i = 0; i < _ticks; i++) {
      final angle = math.pi * 2 * i / _ticks;
      if (angle > sweep) break;
      final direction = Offset(math.sin(angle), -math.cos(angle));
      canvas.drawLine(center + direction * (radius + 5), center + direction * (radius + 9), tick);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color || old.track != track;
}
