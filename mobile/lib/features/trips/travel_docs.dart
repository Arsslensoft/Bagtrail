import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../ui/ui.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/boarding_pass.dart';
import '../../utils/links.dart';

/// The paper the tag is printed on, and its ink: the same in both schemes, as paper is.
const _paper = Color(0xFFF3F1EA);
const _ink = Color(0xFF121314);
const _inkSoft = Color(0xFF4A4D52);

/// Where the tag hangs from: the middle of its punched hole, from the top of
/// the tag's box. The paper starts 22px down, its text 60px down.
const _holeCentre = 40.0;

/// Opens a link outside the app, like a flight on FlightAware. Tests override it.
final externalUrlOpenerProvider = Provider<Future<void> Function(Uri url)>((ref) => openExternalUrl);

/// Barcode-looking bars from the tag's digits, the same every time. Decorative.
List<({double width, bool ink})> _barsFor(String digits) => [
  for (var k = 0; k < 64; k++)
    (width: ((int.tryParse(digits.isEmpty ? '0' : digits[k % digits.length]) ?? 0) * 7 + k * 3) % 4 + 1.0, ink: k.isEven),
];

/// The baggage tag drawn as the paper tag it is, swinging in on its strap:
/// the airline, the destination's code in big letters, bars, and the tag
/// number grouped for reading.
class LuggageTag extends StatefulWidget {
  const LuggageTag({super.key, required this.info, this.destinationCode, this.destinationName, this.flightNumber, this.dateLabel});

  final BaggageTagInfo info;
  final String? destinationCode;
  final String? destinationName;
  final String? flightNumber;
  final String? dateLabel;

  @override
  State<LuggageTag> createState() => _LuggageTagState();
}

class _LuggageTagState extends State<LuggageTag> with SingleTickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _swing.value = 1;
    } else {
      _swing.forward();
    }
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  /// `lo-swing`: in from -14° and 10px up, past to 6°, back to -2.5°, and still.
  static double _angle(double t) {
    const keys = [(0.0, -14.0), (0.45, 6.0), (0.7, -2.5), (1.0, 0.0)];
    for (var i = 1; i < keys.length; i++) {
      final (t0, a0) = keys[i - 1];
      final (t1, a1) = keys[i];
      if (t <= t1) return (a0 + (a1 - a0) * Curves.easeInOut.transform((t - t0) / (t1 - t0))) * math.pi / 180;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final info = widget.info;
    final airline = info.airline?.name.toUpperCase() ?? 'AIRLINE ${info.unknownPrefix ?? ''}'.trim();
    final meta = [?widget.flightNumber, ?widget.dateLabel?.toUpperCase()].where((part) => part.isNotEmpty).join(' · ');
    final destination = widget.destinationCode;
    final name = widget.destinationName;

    final tag = Container(
      width: 260,
      margin: const EdgeInsets.only(top: 22),
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 18),
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22), bottom: Radius.circular(18)),
        boxShadow: [BoxShadow(color: c.shadow, blurRadius: 60, spreadRadius: -24, offset: const Offset(0, 30))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          // The airline on the left and the flight and date on the right; when
          // both don't fit on one line, the flight and date go under it.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  airline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: uiFont, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.3, color: _ink),
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.mono(size: 11, color: _ink),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            destination == null || destination.isEmpty ? '— — —' : destination,
            style: t.mono(size: 56, weight: FontWeight.w700, color: _ink).copyWith(height: 1, letterSpacing: -1.1),
          ),
          const SizedBox(height: 4),
          Text(
            name == null || name.isEmpty ? 'DESTINATION NOT SET' : name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: uiFont, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.9, color: _inkSoft),
          ),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: SizedBox(
              height: 58,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final bar in _barsFor(info.raw))
                    SizedBox(
                      width: bar.width,
                      child: bar.ink ? const ColoredBox(color: _ink) : null,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(formatBaggageTag(info.raw), style: t.mono(size: 17, color: _ink).copyWith(letterSpacing: 2)),
          ),
        ],
      ),
    );

    return Center(
      child: AnimatedBuilder(
        animation: _swing,
        child: SizedBox(
          width: 260,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              tag,
              // The strap, looping up out of the hole.
              const Positioned(
                top: -8,
                child: ExcludeSemantics(
                  child: CustomPaint(size: Size(40, 52), painter: _StrapPainter()),
                ),
              ),
              // The punched hole, 10px into the paper and clear of the airline's
              // name, showing the page through it.
              Positioned(
                top: _holeCentre - 8,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: c.bg,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFD8D3C4), width: 3),
                  ),
                ),
              ),
            ],
          ),
        ),
        builder: (context, child) {
          final value = _swing.value;
          if (value >= 1) return child!;
          return Opacity(
            opacity: (value / 0.18).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -10 * (1 - (value / 0.45).clamp(0.0, 1.0))),
              child: Transform.rotate(
                angle: _angle(value),
                alignment: Alignment.topCenter,
                origin: const Offset(0, _holeCentre),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StrapPainter extends CustomPainter {
  const _StrapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, size.height - 4)
      ..cubicTo(size.width / 2 - 15, size.height - 26, size.width / 2 + 15, size.height - 36, size.width / 2, 0);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFC9B48A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_StrapPainter oldDelegate) => false;
}

/// What each part of a tag number means: its type, the airline, and the serial.
class TagBreakdown extends StatelessWidget {
  const TagBreakdown({super.key, required this.info});

  final BaggageTagInfo info;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final airline = info.airline;
    final rows = [
      (label: 'Tag type', code: info.typeDigit, value: info.typeLabel, extra: null),
      (label: 'Airline', code: info.prefix, value: airline?.name ?? 'Unknown airline', extra: airline?.iata),
      (label: 'Serial', code: info.serial, value: null, extra: null),
    ];
    return Rise(
      offset: -6,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.line),
        ),
        child: Column(
          children: [
            for (final (i, row) in rows.indexed)
              Container(
                constraints: const BoxConstraints(minHeight: 46),
                decoration: BoxDecoration(
                  border: i < rows.length - 1 ? Border(bottom: BorderSide(color: c.ink.withValues(alpha: 0.06))) : null,
                ),
                child: Row(
                  children: [
                    Text(row.label, style: t.small.copyWith(color: c.text2)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: row.code,
                              style: t.mono(size: 14, weight: FontWeight.w500, color: c.text3),
                            ),
                            if (row.value != null)
                              TextSpan(
                                text: '  ${row.value}',
                                style: TextStyle(color: row.value == 'Unknown airline' ? c.text3 : c.text),
                              ),
                            if (row.extra != null)
                              TextSpan(
                                text: '  ${row.extra}',
                                style: t.mono(size: 14, weight: FontWeight.w500, color: c.text3),
                              ),
                          ],
                        ),
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.small.copyWith(color: c.text),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A scanned boarding pass, laid out like the paper one: the passenger, the
/// route with a plane between the codes, a tear line, and the flight's
/// details, with a link to track the flight.
class BoardingPassTicket extends ConsumerWidget {
  const BoardingPassTicket({super.key, required this.bp});

  final BoardingPassData bp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    Widget dashes() => Expanded(
      child: CustomPaint(size: const Size(double.infinity, 2), painter: _DashPainter(c.ink.withValues(alpha: 0.18))),
    );
    final fields = [
      _PassField(label: 'Flight', value: bp.flight, mono: true),
      _PassField(
        label: 'Date',
        value: bp.dayLabel(now: ref.watch(clockProvider)()),
      ),
      _PassField(label: 'Seat', value: bp.seat, mono: true, accent: true),
      _PassField(label: 'Cabin', value: bp.compartmentLabel),
      _PassField(label: 'PNR', value: bp.pnr, mono: true),
      if (bp.sequenceNumber.isNotEmpty) _PassField(label: 'Seq', value: bp.sequenceNumber, mono: true),
    ];
    final track = Uri.parse('https://flightaware.com/live/flight/${bp.carrier}${bp.flightNumber}');

    return Rise(
      delay: const Duration(milliseconds: 120),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: c.line),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PASSENGER', style: t.eyebrow(color: c.text3)),
                    const SizedBox(height: 2),
                    Text('${bp.lastName} / ${bp.firstName}', style: t.mono(size: 16)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text(bp.fromAirport, style: t.mono(size: 26)),
                        const SizedBox(width: 10),
                        dashes(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Transform.rotate(
                            angle: math.pi / 2,
                            child: Icon(Icons.flight_rounded, size: 20, color: c.accent),
                          ),
                        ),
                        dashes(),
                        const SizedBox(width: 10),
                        Text(bp.toAirport, style: t.mono(size: 26)),
                      ],
                    ),
                  ],
                ),
              ),
              const Perforation(),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 2 * 10) / 3;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 14,
                      children: [for (final field in fields) SizedBox(width: width, child: field)],
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: Icon(Icons.open_in_new_rounded, size: 15, color: c.text),
                    label: const Text('Track on FlightAware'),
                    side: BorderSide(color: c.lineStrong),
                    backgroundColor: c.surface,
                    onPressed: () async {
                      try {
                        await ref.read(externalUrlOpenerProvider)(track);
                      } catch (_) {
                        if (context.mounted) showAppSnack(context, "Couldn't open FlightAware");
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PassField extends StatelessWidget {
  const _PassField({required this.label, required this.value, this.mono = false, this.accent = false});

  final String label;
  final String value;
  final bool mono;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final color = accent ? c.accent : c.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: t.eyebrow(color: c.text3).copyWith(fontSize: 10)),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '—' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: mono ? t.mono(size: 15, color: color) : t.bodyStrong.copyWith(fontSize: 15, color: color),
        ),
      ],
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
