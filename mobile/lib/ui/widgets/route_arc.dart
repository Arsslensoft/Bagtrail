import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// How a [RouteArc]'s plane flies.
enum RouteArcMode {
  /// The plane keeps flying the route, a glowing trail behind it, while the
  /// destination pings. It never settles: in widget tests, pump a duration
  /// rather than `pumpAndSettle`, or turn animations off.
  loop,

  /// The route draws in and the plane lands, once, with a ping on arrival.
  once,
}

/// One flight in [RouteArcMode.loop], and its easing (`lo-fly-loop`).
const _loopPeriod = Duration(milliseconds: 3600);
const _loopCurve = Cubic(.45, 0, .25, 1);

/// The [RouteArcMode.once] flight, and the ping after it lands.
const _flight = Duration(milliseconds: 1400);
const _landingPing = Duration(milliseconds: 900);

/// The dotted flight arc between two airport codes, with a plane flying
/// it. Decorative, so screen readers skip it.
///
/// ```dart
/// RouteArc(width: 112, height: 52, mode: RouteArcMode.once)
/// ```
class RouteArc extends StatefulWidget {
  const RouteArc({
    super.key,
    required this.width,
    required this.height,
    this.mode = RouteArcMode.loop,
    this.color,
    this.delay = const Duration(milliseconds: 500),
  });

  final double width;
  final double height;
  final RouteArcMode mode;

  /// The plane, trail and ping; the accent by default.
  final Color? color;

  /// Waited before a [RouteArcMode.once] flight takes off.
  final Duration delay;

  @override
  State<RouteArc> createState() => _RouteArcState();
}

class _RouteArcState extends State<RouteArc> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool? _reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = Motion.reduced(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    _start();
  }

  @override
  void didUpdateWidget(RouteArc old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) _start();
  }

  void _start() {
    _controller.stop();
    if (_reduced!) {
      _controller.value = widget.mode == RouteArcMode.loop ? 0.5 : 1;
      return;
    }
    if (widget.mode == RouteArcMode.loop) {
      _controller.duration = _loopPeriod;
      _controller.repeat();
    } else {
      _controller.duration = widget.delay + _flight + _landingPing;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final accent = widget.color ?? c.accent;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: CustomPaint(
          painter: _RoutePainter(
            animation: _controller,
            mode: widget.mode,
            reduced: _reduced ?? false,
            delay: widget.delay,
            dots: c.ink.withValues(alpha: 0.22),
            ends: c.text,
            accent: accent,
          ),
        ),
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter({
    required this.animation,
    required this.mode,
    required this.reduced,
    required this.delay,
    required this.dots,
    required this.ends,
    required this.accent,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final RouteArcMode mode;
  final bool reduced;
  final Duration delay;
  final Color dots;
  final Color ends;
  final Color accent;

  late final TextPainter _plane = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(Icons.flight_rounded.codePoint),
      style: TextStyle(fontFamily: Icons.flight_rounded.fontFamily, package: Icons.flight_rounded.fontPackage, fontSize: 19, color: accent),
    ),
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height - 8;
    final start = Offset(4, baseline);
    final end = Offset(size.width - 4, baseline);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(size.width / 2, -size.height * 0.22, end.dx, end.dy);
    final metric = path.computeMetrics().first;
    final length = metric.length;

    // The dotted route.
    final points = [for (var d = 0.0; d <= length; d += 7) metric.getTangentForOffset(d)!.position];
    canvas.drawPoints(
      ui.PointMode.points,
      points,
      Paint()
        ..color = dots
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    final t = animation.value;
    if (mode == RouteArcMode.loop) {
      _paintLoop(canvas, metric, length, t, end);
    } else {
      _paintOnce(canvas, metric, length, t, end);
    }
    canvas.drawCircle(start, 3, Paint()..color = ends);
  }

  void _paintLoop(Canvas canvas, ui.PathMetric metric, double length, double t, Offset end) {
    // The destination, pinging twice a flight.
    canvas.drawCircle(end, 4, Paint()..color = accent);
    if (!reduced) _ping(canvas, end, (t * 2) % 1);

    if (reduced) {
      _paintPlane(canvas, metric, length * 0.5, 1);
      return;
    }
    final at = _loopCurve.transform(t) * length;
    final opacity = t < 0.12 ? t / 0.12 : (t > 0.88 ? (1 - t) / 0.12 : 1.0);
    _trail(canvas, metric, at, 34, opacity);
    _paintPlane(canvas, metric, at, opacity);
  }

  void _paintOnce(Canvas canvas, ui.PathMetric metric, double length, double t, Offset end) {
    final total = (delay + _flight + _landingPing).inMicroseconds;
    final takeOff = delay.inMicroseconds / total;
    final landing = (delay + _flight).inMicroseconds / total;
    final flown = reduced ? 1.0 : Motion.inOut.transform(((t - takeOff) / (landing - takeOff)).clamp(0.0, 1.0));
    final at = flown * length;

    if (at > 0) {
      final drawn = metric.extractPath(0, at);
      canvas.drawPath(
        drawn,
        Paint()
          ..color = accent.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawPath(
        drawn,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    final landed = flown >= 1;
    canvas.drawCircle(end, 3, Paint()..color = landed ? accent : ends);
    if (landed && !reduced && t < 1) _ping(canvas, end, ((t - landing) / (1 - landing)).clamp(0.0, 1.0));
    _paintPlane(canvas, metric, at, 1);
  }

  /// A comet tail of [span] px behind the plane, brightest at its head.
  void _trail(Canvas canvas, ui.PathMetric metric, double at, double span, double opacity) {
    final from = math.max(0.0, at - span);
    if (at - from < 1) return;
    final tail = metric.getTangentForOffset(from)!.position;
    final head = metric.getTangentForOffset(at)!.position;
    final shader = ui.Gradient.linear(tail, head, [accent.withValues(alpha: 0), accent.withValues(alpha: opacity)]);
    final segment = metric.extractPath(from, at);
    canvas.drawPath(
      segment,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      segment,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  /// A ring growing out of [at] and fading, [phase] of the way through.
  void _ping(Canvas canvas, Offset at, double phase) {
    final eased = Motion.out.transform(phase);
    canvas.drawCircle(
      at,
      9 * (0.4 + 1.3 * eased),
      Paint()
        ..color = accent.withValues(alpha: 0.9 * (1 - eased))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  /// The plane at [distance] along the route, nose along the curve.
  void _paintPlane(Canvas canvas, ui.PathMetric metric, double distance, double opacity) {
    if (opacity <= 0) return;
    final tangent = metric.getTangentForOffset(distance.clamp(0, metric.length))!;
    canvas.save();
    canvas.translate(tangent.position.dx, tangent.position.dy);
    // The icon points up; turn it to face along the curve.
    canvas.rotate(math.atan2(tangent.vector.dy, tangent.vector.dx) + math.pi / 2);
    final offset = Offset(-_plane.width / 2, -_plane.height / 2);
    if (opacity < 1) {
      canvas.saveLayer(offset & _plane.size, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
      _plane.paint(canvas, offset);
      canvas.restore();
    } else {
      _plane.paint(canvas, offset);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.mode != mode || old.reduced != reduced || old.dots != dots || old.ends != ends || old.accent != accent || old.delay != delay;
}
