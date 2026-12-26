import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ui/ui.dart';

/// Glass over the camera: white at 12% behind a 16px blur, as the
/// Capacitor app's `glassButtonSx`.
const cameraGlass = Color(0x1FFFFFFF);

/// Text over the camera, kept readable on a bright scene.
const cameraTextShadow = [
  Shadow(color: Color(0xBF000000), blurRadius: 12, offset: Offset(0, 1)),
  Shadow(color: Color(0x80000000), blurRadius: 2),
];

/// A frosted panel over the camera.
class FrostedBox extends StatelessWidget {
  const FrostedBox({super.key, required this.child, this.radius = 22, this.color = cameraGlass, this.border});

  final Widget child;
  final double radius;
  final Color color;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: border),
        child: child,
      ),
    ),
  );
}

/// The 44px round frosted button of camera screens: close, torch, switch camera.
class GlassButton extends StatelessWidget {
  const GlassButton({super.key, required this.icon, required this.label, this.onPressed, this.selected, this.size = 44});

  final IconData icon;

  /// Read out by screen readers and shown on long press.
  final String label;
  final VoidCallback? onPressed;

  /// For toggles like the torch: lit while on.
  final bool? selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    final enabled = onPressed != null;
    return Tooltip(
      message: label,
      child: Semantics(
        toggled: selected,
        child: Pressable(
          onTap: onPressed,
          scale: 0.9,
          semanticLabel: label,
          borderRadius: BorderRadius.circular(size / 2),
          child: SizedBox.square(
            dimension: size,
            child: ClipOval(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: AnimatedContainer(
                  duration: Motion.medium,
                  curve: Motion.out,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? const Color(0xFFF2F4F7) : cameraGlass,
                    border: Border.all(color: Colors.white.withValues(alpha: on ? 0 : 0.14)),
                  ),
                  child: Icon(
                    icon,
                    size: size * 0.5,
                    color: on
                        ? const Color(0xFF0B0D10)
                        : enabled
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The viewfinder over the camera: the scene dimmed around a rounded
/// cut-out, corner brackets that settle in when the camera goes live and
/// snap tight on a read, a glowing line sweeping through it, and a badge
/// naming the code just read.
class Viewfinder extends StatelessWidget {
  const Viewfinder({
    super.key,
    required this.frame,
    required this.intro,
    required this.sweep,
    required this.snap,
    required this.badge,
    required this.flash,
    required this.scanning,
    this.badgeLabel,
    this.reads = 0,
    this.dim = const Color(0x80000000),
    this.radius = 24,
  });

  /// Where the cut-out is, in this widget's box.
  final Rect frame;

  /// 0 to 1 as the corners settle in.
  final Animation<double> intro;

  /// 0 to 1 and back, the scan line's position.
  final Animation<double> sweep;

  /// 0 to 1 over the squeeze after a read.
  final Animation<double> snap;

  /// 0 to 1 over the badge's life: in, held, out.
  final Animation<double> badge;

  /// Just read: the corners light up and the line hides.
  final bool flash;

  /// Whether the line sweeps at all (not while the scanner is paused).
  final bool scanning;
  final String? badgeLabel;

  /// Reads so far; each one replays the badge.
  final int reads;
  final Color dim;
  final double radius;

  static final _squeeze = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.94).chain(CurveTween(curve: Curves.easeOut)), weight: 30),
    TweenSequenceItem(tween: Tween(begin: 0.94, end: 1.03).chain(CurveTween(curve: Curves.easeInOut)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.03, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
  ]);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedBuilder(
      animation: Listenable.merge([intro, snap, sweep, badge]),
      builder: (context, _) {
        final settle = Motion.spring.transform(intro.value.clamp(0, 1));
        final scale = _squeeze.transform(snap.value);
        final grow = 22 * (1 - settle);
        final breathe = scanning && !flash ? 1.6 * math.sin(sweep.value * math.pi) : 0.0;
        final hole = Rect.fromCenter(center: frame.center, width: frame.width * scale, height: frame.height * scale);
        final corners = hole.inflate(grow - breathe);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _FramePainter(
                  hole: hole,
                  corners: corners,
                  radius: radius,
                  dim: dim,
                  cornerColor: Color.lerp(Colors.white, c.accent, flash ? 1 : 0)!,
                  cornerOpacity: settle.clamp(0, 1),
                  glow: flash ? c.accent : null,
                ),
              ),
            ),
            if (scanning) _ScanLine(frame: hole, sweep: sweep, hidden: flash, color: c.accent, radius: radius * scale),
            if (reads > 0 && badgeLabel != null)
              Positioned(
                left: 0,
                right: 0,
                top: hole.top - 14 - 34,
                child: _Badge(key: ValueKey(reads), label: badgeLabel!, progress: badge),
              ),
          ],
        );
      },
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({
    required this.hole,
    required this.corners,
    required this.radius,
    required this.dim,
    required this.cornerColor,
    required this.cornerOpacity,
    required this.glow,
  });

  final Rect hole;
  final Rect corners;
  final double radius;
  final Color dim;
  final Color cornerColor;
  final double cornerOpacity;
  final Color? glow;

  static const _arm = 34.0;
  static const _bend = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cutout = RRect.fromRectAndRadius(hole, Radius.circular(radius));
    final scrim = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(cutout));
    canvas.drawPath(scrim, Paint()..color = dim);

    if (glow != null) {
      canvas.drawRRect(
        cutout,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = glow!.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }

    if (cornerOpacity <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..color = cornerColor.withValues(alpha: cornerColor.a * cornerOpacity);
    final r = corners;
    final bend = math.min(_bend, math.min(r.width, r.height) / 3);
    final arm = math.max(bend + 6, math.min(_arm, math.min(r.width, r.height) / 2.4));
    // Top left, top right, bottom right, bottom left: each an L with a rounded bend.
    canvas.drawPath(
      Path()
        ..moveTo(r.left, r.top + arm)
        ..lineTo(r.left, r.top + bend)
        ..arcToPoint(Offset(r.left + bend, r.top), radius: Radius.circular(bend))
        ..lineTo(r.left + arm, r.top)
        ..moveTo(r.right - arm, r.top)
        ..lineTo(r.right - bend, r.top)
        ..arcToPoint(Offset(r.right, r.top + bend), radius: Radius.circular(bend))
        ..lineTo(r.right, r.top + arm)
        ..moveTo(r.right, r.bottom - arm)
        ..lineTo(r.right, r.bottom - bend)
        ..arcToPoint(Offset(r.right - bend, r.bottom), radius: Radius.circular(bend))
        ..lineTo(r.right - arm, r.bottom)
        ..moveTo(r.left + arm, r.bottom)
        ..lineTo(r.left + bend, r.bottom)
        ..arcToPoint(Offset(r.left, r.bottom - bend), radius: Radius.circular(bend))
        ..lineTo(r.left, r.bottom - arm),
      paint,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.hole != hole ||
      old.corners != corners ||
      old.dim != dim ||
      old.cornerColor != cornerColor ||
      old.cornerOpacity != cornerOpacity ||
      old.glow != glow;
}

/// The glowing line that sweeps up and down the viewfinder, trailing a
/// faint beam behind it.
class _ScanLine extends StatelessWidget {
  const _ScanLine({required this.frame, required this.sweep, required this.hidden, required this.color, required this.radius});

  final Rect frame;
  final Animation<double> sweep;
  final bool hidden;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: frame,
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: hidden ? 0 : 1,
        duration: const Duration(milliseconds: 200),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: CustomPaint(
            painter: _BeamPainter(
              position: sweep.value,
              down: sweep.status != AnimationStatus.reverse,
              moving: sweep.isAnimating,
              color: color,
            ),
          ),
        ),
      ),
    ),
  );
}

class _BeamPainter extends CustomPainter {
  const _BeamPainter({required this.position, required this.down, required this.moving, required this.color});

  final double position;
  final bool down;
  final bool moving;
  final Color color;

  /// cubic-bezier(.45,0,.55,1), the Capacitor app's sweep.
  static const _ease = Cubic(.45, 0, .55, 1);
  static const _inset = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final travel = math.max(0.0, size.height - _inset * 2 - 2);
    final y = _inset + travel * _ease.transform(position.clamp(0, 1)) + 1;
    final left = _inset;
    final right = size.width - _inset;
    if (right <= left) return;
    Shader across(Rect rect, double alpha) => LinearGradient(
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha),
        color.withValues(alpha: 0),
      ],
      stops: const [0, 0.2, 0.8, 1],
    ).createShader(rect);

    if (moving) {
      // The beam it leaves behind, fading away from the line.
      const tail = 44.0;
      final beam = down ? Rect.fromLTRB(left, y - tail, right, y) : Rect.fromLTRB(left, y, right, y + tail);
      canvas.saveLayer(beam, Paint());
      canvas.drawRect(beam, Paint()..shader = across(beam, 0.22));
      canvas.drawRect(
        beam,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            begin: down ? Alignment.bottomCenter : Alignment.topCenter,
            end: down ? Alignment.topCenter : Alignment.bottomCenter,
            colors: const [Color(0xFF000000), Color(0x00000000)],
          ).createShader(beam),
      );
      canvas.restore();
    }

    final glow = Rect.fromLTRB(left, y - 5, right, y + 5);
    canvas.drawRect(
      glow,
      Paint()
        ..shader = across(glow, 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    final line = Rect.fromLTRB(left, y - 1, right, y + 1);
    canvas.drawRRect(RRect.fromRectAndRadius(line, const Radius.circular(1)), Paint()..shader = across(line, 1));
    // A brighter core, so the line reads as light rather than paint.
    final core = Rect.fromLTRB(left + (right - left) * 0.25, y - 0.5, right - (right - left) * 0.25, y + 0.5);
    canvas.drawRect(
      core,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)],
        ).createShader(core),
    );
  }

  @override
  bool shouldRepaint(_BeamPainter old) => old.position != position || old.down != down || old.moving != moving || old.color != color;
}

/// "✓ EAN-13 · 5000159407236" over the viewfinder after a read: pops in,
/// holds, and drifts away.
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.label, required this.progress});

  final String label;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final p = progress.value;
    // In over the first 14%, held, out over the last 18%: lo-badge's 1600ms.
    final enter = Curves.easeOutBack.transform((p / 0.14).clamp(0, 1));
    final leave = Curves.easeIn.transform(((p - 0.82) / 0.18).clamp(0, 1));
    final opacity = (enter.clamp(0.0, 1.0) * (1 - leave)).clamp(0.0, 1.0);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        label: label,
        child: ExcludeSemantics(
          child: Center(
            child: Opacity(
              opacity: opacity,
              child: Transform.translate(
                offset: Offset(0, 10 * (1 - enter) - 8 * leave),
                child: Transform.scale(
                  scale: 0.86 + 0.14 * enter,
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(17),
                      boxShadow: [
                        BoxShadow(color: c.accent.withValues(alpha: 0.55), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10)),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                        const SizedBox(width: 6),
                        Text(label, maxLines: 1, style: t.mono(size: 13, color: c.onAccent)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
