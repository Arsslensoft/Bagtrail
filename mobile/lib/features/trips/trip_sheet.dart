import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../../utils/airports.dart';
import '../../utils/boarding_pass.dart';
import '../scan/barcode_scanner.dart';
import 'reveal.dart';
import 'zone_picker.dart';

/// Opens the trip form over the page: a new trip, or [existing] to edit.
/// Saves it, and resolves to the saved trip, or null when cancelled. With
/// [startWithScanner] the boarding pass scanner opens first, to fill it in.
Future<Trip?> showTripSheet(BuildContext context, {Trip? existing, bool startWithScanner = false}) =>
    showAppSheet<Trip>(context, (_) => TripSheet(existing: existing, startWithScanner: startWithScanner));

/// Coral, so a new trip stands apart from its bags, which start in sand.
final _defaultColor = luggageColors[2].hex;

final _iataCode = RegExp(r'^[A-Z]{3}$');

const _notABoardingPass = 'This barcode is not a recognised boarding pass.';

/// [instant] on the clocks of [zone], to the minute, as a [DateTimeField]
/// holds it: in a UTC [DateTime], which only carries the reading and never
/// shifts it, since UTC has no summer time to skip a time the flight's
/// zone has.
DateTime fieldClock(DateTime instant, String? zone) {
  final clock = clockIn(instant, zone);
  return DateTime.utc(clock.year, clock.month, clock.day, clock.hour, clock.minute);
}

/// [zone] when the database knows it, else null.
String? _known(String? zone) => zoneNamed(zone) == null ? null : zone;

/// The trip form: a boarding pass scan that fills it in, the name, the
/// route with its cities, the flight, the dates and times, and a colour.
/// The Capacitor app's `CreateTripDialog`.
class TripSheet extends ConsumerStatefulWidget {
  const TripSheet({super.key, this.existing, this.startWithScanner = false});

  final Trip? existing;

  /// Opens the boarding pass scanner as soon as the sheet opens.
  final bool startWithScanner;

  @override
  ConsumerState<TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends ConsumerState<TripSheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _description = TextEditingController(text: widget.existing?.description ?? '');
  late final _flight = TextEditingController(text: widget.existing?.flightNumber ?? '');
  late final _from = TextEditingController(text: widget.existing?.fromAirportCode ?? '');
  late final _to = TextEditingController(text: widget.existing?.toAirportCode ?? '');
  late final _gate = TextEditingController(text: widget.existing?.gate ?? '');
  late final _terminal = TextEditingController(text: widget.existing?.terminal ?? '');
  late String _color = widget.existing?.color ?? _defaultColor;
  late TripDirection _direction = widget.existing?.direction ?? TripDirection.outgoing;

  /// The phone's time zone as the sheet opened, which a time is typed in
  /// until another is picked.
  late final String? _phone = ref.read(phoneZoneProvider);

  /// The zones the trip keeps for each end of the flight. Null for a new
  /// flight, and on a trip from before trips kept zones, where the times
  /// read on the phone's clock as they always did: a zone is only kept
  /// once a time is typed in or a zone picked, so that saving such a trip
  /// unchanged leaves it as it was.
  late String? _departureZone = widget.existing?.departureZone;
  late String? _arrivalZone = widget.existing?.arrivalZone;

  // The times as their zones' clocks read them; see fieldClock.
  late DateTime? _departure = _clockOf(widget.existing?.departureAt, _departureClock);
  late DateTime? _arrival = _clockOf(widget.existing?.arrivalAt, _arrivalClock);
  late DateTime? _delayed = _clockOf(widget.existing?.estimatedDepartureAt, _departureClock);

  String? _nameError;
  String? _routeError;
  String? _timeError;
  String? _importError;

  /// What the last boarding pass filled in; a new [key] replays the fields' glow.
  ({String summary, int key})? _filled;
  int _swapTurns = 0;

  bool get _editing => widget.existing != null;

  /// The zone the departure, and a delay with it, is typed in: the trip's,
  /// or the phone's. Null only while the phone's zone isn't known, when
  /// the times go by the phone's clock.
  String? get _departureClock => _known(_departureZone) ?? _phone;

  /// The zone the arrival is typed in, as [_departureClock] for the departure.
  String? get _arrivalClock => _known(_arrivalZone) ?? _phone;

  /// [iso] on the clocks of [zone], as a field holds it, or null without a time.
  DateTime? _clockOf(String? iso, String? zone) {
    final instant = parseIso(iso);
    return instant == null ? null : fieldClock(instant, zone);
  }

  @override
  void initState() {
    super.initState();
    if (widget.startWithScanner) WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  @override
  void dispose() {
    for (final controller in [_name, _description, _flight, _from, _to, _gate, _terminal]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _scan() async {
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    final code = await scanBarcode(
      context,
      title: 'Scan boarding pass',
      subtitle: 'Hold the barcode on the pass or in your wallet inside the frame',
      mode: ScanMode.boardingPass,
      validate: (code) {
        if (parseBoardingPass(code.value) != null) return null;
        // Also told in the form, for once the scanner is closed.
        if (mounted) setState(() => _importError = _notABoardingPass);
        return _notABoardingPass;
      },
    );
    final pass = code == null ? null : parseBoardingPass(code.value);
    if (pass == null || !mounted) return;
    _fillFrom(pass);
  }

  void _fillFrom(BoardingPassData pass) {
    unawaited(HapticFeedback.mediumImpact());
    // Noon on the pass's day, on the clock of the zone the departure is typed in.
    final zone = _departureClock;
    final guessed = _clockOf(guessBoardingPassDateTime(pass.julianDate, now: ref.read(clockProvider)(), zone: zone), zone);
    setState(() {
      _from.text = pass.fromAirport;
      _to.text = pass.toAirport;
      _flight.text = pass.flight;
      _routeError = null;
      if (_name.text.trim().isEmpty) {
        _name.text = '${pass.fromAirport} to ${pass.toAirport}';
        _nameError = null;
      }
      if (guessed != null) {
        _departure = guessed;
        _departureZone = zone;
        _timeError = null;
      }
      _filled = (
        summary: [
          pass.flight,
          '${pass.fromAirport} → ${pass.toAirport}',
          // The guessed departure's day, so the summary and the form agree: the
          // pass's own date reads the day of the year in a leap year, and stays
          // so because sealed tag guard records hash it.
          if (guessed != null) DateFormat('MMM d', 'en_US').format(guessed) else pass.date,
          if (pass.seat.isNotEmpty) 'seat ${pass.seat}',
        ].where((part) => part.isNotEmpty).join(' · '),
        key: (_filled?.key ?? 0) + 1,
      );
      _importError = null;
    });
  }

  void _swap() => setState(() {
    final from = _from.text;
    _from.text = _to.text;
    _to.text = from;
    _swapTurns++;
  });

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Name is required');
      return;
    }

    final from = _from.text.trim().toUpperCase();
    final to = _to.text.trim().toUpperCase();
    if (from.isNotEmpty != to.isNotEmpty) {
      setState(() => _routeError = 'Provide both From and To airport codes, or leave both empty.');
      return;
    }
    if ((from.isNotEmpty && !_iataCode.hasMatch(from)) || (to.isNotEmpty && !_iataCode.hasMatch(to))) {
      setState(() => _routeError = 'Use valid 3-letter IATA airport codes (e.g. JFK, LHR).');
      return;
    }

    // Each time is the moment its zone's clock reads it; they are compared
    // as moments, since the arrival's clock may be hours behind the departure's.
    final departure = _departure == null ? null : instantAt(_departure!, _departureClock);
    final arrival = _arrival == null ? null : instantAt(_arrival!, _arrivalClock);
    if (departure != null && arrival != null && arrival.isBefore(departure)) {
      setState(() => _timeError = 'Arrival must be after departure.');
      return;
    }

    String? orNull(String text) => text.trim().isEmpty ? null : text.trim();
    final description = orNull(_description.text);
    final flight = orNull(_flight.text);
    final departureAt = departure == null ? null : isoString(departure);
    final arrivalAt = arrival == null ? null : isoString(arrival);
    // A delay means nothing without the scheduled time it moves.
    final delayed = departure == null ? null : _delayed;
    final estimatedDepartureAt = delayed == null ? null : isoString(instantAt(delayed, _departureClock));
    // A zone means nothing without a time.
    final departureZone = departure == null ? null : _departureZone;
    final arrivalZone = arrival == null ? null : _arrivalZone;
    final gate = orNull(_gate.text.toUpperCase());
    final terminal = orNull(_terminal.text.toUpperCase());
    final repository = ref.read(tripsRepositoryProvider);
    final existing = widget.existing;
    final trip = existing == null
        ? repository.createTrip(
            name: name,
            description: description,
            color: _color,
            direction: _direction,
            flightNumber: flight,
            fromAirportCode: orNull(from),
            toAirportCode: orNull(to),
            departureAt: departureAt,
            arrivalAt: arrivalAt,
            estimatedDepartureAt: estimatedDepartureAt,
            departureZone: departureZone,
            arrivalZone: arrivalZone,
            gate: gate,
            terminal: terminal,
          )
        : repository.updateTrip(
            existing.id,
            (trip) => trip.copyWith(
              name: name,
              description: description,
              color: _color,
              direction: _direction,
              flightNumber: flight,
              fromAirportCode: orNull(from),
              toAirportCode: orNull(to),
              departureAt: departureAt,
              arrivalAt: arrivalAt,
              estimatedDepartureAt: estimatedDepartureAt,
              departureZone: departureZone,
              arrivalZone: arrivalZone,
              gate: gate,
              terminal: terminal,
            ),
          );
    unawaited(HapticFeedback.lightImpact());
    Navigator.of(context).pop(trip);
  }

  /// The city of a three-letter code: looked up online, and from the
  /// built-in table until the answer comes.
  String? _cityOf(String code) {
    final normalized = code.trim().toUpperCase();
    if (normalized.length != 3) return null;
    final airport = ref.watch(airportInfoProvider(normalized)).value ?? resolveAirportCode(normalized);
    return airport?.city;
  }

  /// The airport typed in [controller], by its code and city, for the zone
  /// picker to offer the zone of its city first.
  ({String code, String city})? _airport(TextEditingController controller) {
    final code = controller.text.trim().toUpperCase();
    final city = _cityOf(code);
    return city == null || city.isEmpty ? null : (code: code, city: city);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final glow = _filled?.key;
    Widget gap(Widget child, {double bottom = 18}) => Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: child,
    );

    return AppSheet(
      title: _editing ? 'Edit trip' : 'New trip',
      icon: _editing ? Icons.edit_outlined : Icons.flight_takeoff_rounded,
      actions: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop()),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: AppButton(label: _editing ? 'Save' : 'Create', large: true, expand: true, onPressed: _save),
            ),
          ],
        ),
      ],
      children: [
        gap(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ScanCard(filled: _filled?.summary, onTap: _scan),
              Reveal(
                child: _importError == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Notice(message: _importError!, tone: NoticeTone.error),
                      ),
              ),
            ],
          ),
        ),
        gap(const _OrDivider()),
        gap(
          _FillGlow(
            trigger: glow,
            child: TextField(
              controller: _name,
              autofocus: !widget.startWithScanner,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              onChanged: (text) {
                if (text.trim().isNotEmpty && _nameError != null) setState(() => _nameError = null);
              },
              decoration: InputDecoration(labelText: 'Trip name', hintText: 'e.g. Paris, autumn', errorText: _nameError),
            ),
          ),
        ),
        gap(
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Description (optional)', hintText: 'e.g. Conference, then a weekend away'),
          ),
          bottom: 22,
        ),
        gap(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Text('Direction', style: t.smallStrong.copyWith(color: c.textBody)),
              ),
              const SizedBox(height: 10),
              SegmentedControl<TripDirection>(
                semanticLabel: 'Direction',
                height: 48,
                value: _direction,
                onChanged: (direction) => setState(() => _direction = direction),
                options: const [
                  SegmentOption(TripDirection.outgoing, 'Outgoing', icon: Icons.flight_takeoff_rounded),
                  SegmentOption(TripDirection.incoming, 'Incoming', icon: Icons.flight_land_rounded),
                ],
              ),
            ],
          ),
          bottom: 22,
        ),
        gap(_route(glow), bottom: 10),
        gap(
          _FillGlow(
            trigger: glow,
            child: TextField(
              controller: _flight,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [_UpperCase()],
              style: t.mono(size: 16, weight: FontWeight.w500).copyWith(letterSpacing: 1),
              decoration: const InputDecoration(labelText: 'Flight number', hintText: 'e.g. TU724'),
            ),
          ),
        ),
        gap(_dates(glow), bottom: 22),
        gap(GateFields(gate: _gate, terminal: _terminal), bottom: 22),
        gap(ColorSwatches(value: _color, onChanged: (color) => setState(() => _color = color)), bottom: 4),
      ],
    );
  }

  Widget _route(int? glow) {
    final c = context.c;
    final t = context.t;
    Widget codeField(TextEditingController controller, String label, String hint) => _FillGlow(
      trigger: glow,
      child: TextField(
        controller: controller,
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [_UpperCase(), LengthLimitingTextInputFormatter(3)],
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (_) => setState(() => _routeError = null),
        style: t.mono(size: 22).copyWith(letterSpacing: 2.6),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          hintStyle: t.mono(size: 22, color: c.textMuted.withValues(alpha: 0.6)).copyWith(letterSpacing: 2.6),
          helperText: _cityOf(controller.text) ?? ' ',
          helperMaxLines: 1,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: codeField(_from, 'From', 'TUN')),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: _SwapButton(turns: _swapTurns, onTap: _swap),
            ),
            Expanded(child: codeField(_to, 'To', 'CDG')),
          ],
        ),
        if (_routeError != null) _FieldError(_routeError!),
      ],
    );
  }

  Widget _dates(int? glow) {
    final c = context.c;
    final t = context.t;
    final now = ref.watch(clockProvider)();
    // Today at noon on the departure's clock, where the pickers start.
    final today = clockIn(now, _departureClock);
    final noon = DateTime.utc(today.year, today.month, today.day, 12);
    final departure = _departure == null ? null : instantAt(_departure!, _departureClock);
    final arrival = _arrival == null ? null : instantAt(_arrival!, _arrivalClock);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FillGlow(
          trigger: glow,
          child: DateTimeField(
            label: 'Departure',
            value: _departure,
            fallback: noon,
            onChanged: (time) => setState(() {
              _departure = time;
              // Kept from now on: the time was typed on this zone's clock.
              _departureZone = _departureClock;
              _timeError = null;
            }),
            zone: ZoneButton(
              label: 'Departure',
              zone: _departureClock,
              at: departure ?? now,
              phone: _phone,
              airport: _airport(_from),
              onChanged: (zone) => setState(() {
                _departureZone = zone;
                _timeError = null;
              }),
            ),
          ),
        ),
        const SizedBox(height: 14),
        DateTimeField(
          label: 'Arrival (optional)',
          value: _arrival,
          // The departure, on the arrival's clock: the flight lands after it.
          fallback: departure == null ? noon : fieldClock(departure, _arrivalClock),
          onChanged: (time) => setState(() {
            _arrival = time;
            _arrivalZone = _arrivalClock;
            _timeError = null;
          }),
          zone: ZoneButton(
            label: 'Arrival',
            zone: _arrivalClock,
            at: arrival ?? departure ?? now,
            phone: _phone,
            airport: _airport(_to),
            onChanged: (zone) => setState(() {
              _arrivalZone = zone;
              _timeError = null;
            }),
          ),
        ),
        if (_departure != null) ...[
          const SizedBox(height: 14),
          DateTimeField(
            label: 'Delayed to (optional)',
            value: _delayed,
            fallback: _departure!,
            onChanged: (time) => setState(() {
              _delayed = time;
              _departureZone = _departureClock;
            }),
            // The flight still leaves from the same airport.
            zone: ZoneButton(label: 'Delayed to', zone: _departureClock, at: departure!),
          ),
        ],
        if (_filled != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: c.warn),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Boarding passes carry the date only — confirm the time.', style: t.caption.copyWith(color: c.warn)),
                ),
              ],
            ),
          ),
        if (_timeError != null) _FieldError(_timeError!),
      ],
    );
  }
}

/// The gate and the terminal side by side, as the airport's screens show
/// them. Boarding passes don't carry them, so they are typed in.
class GateFields extends StatelessWidget {
  const GateFields({super.key, required this.gate, required this.terminal});

  final TextEditingController gate;
  final TextEditingController terminal;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    Widget field(TextEditingController controller, String label, String hint) => TextField(
      controller: controller,
      textCapitalization: TextCapitalization.characters,
      inputFormatters: [_UpperCase(), LengthLimitingTextInputFormatter(6)],
      autocorrect: false,
      enableSuggestions: false,
      style: t.mono(size: 16, weight: FontWeight.w500).copyWith(letterSpacing: 1),
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
    return Row(
      children: [
        Expanded(child: field(terminal, 'Terminal (optional)', 'e.g. 2E')),
        const SizedBox(width: 10),
        Expanded(child: field(gate, 'Gate (optional)', 'e.g. K32')),
      ],
    );
  }
}

/// Upper-cases what is typed, as airport codes and flight numbers are written.
class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

/// A problem with a group of fields, said under them and read out as it appears.
class _FieldError extends StatelessWidget {
  const _FieldError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, left: 4),
    child: Semantics(
      liveRegion: true,
      child: Text(message, style: context.t.caption.copyWith(color: context.c.danger)),
    ),
  );
}

/// The way into scanning: a little barcode, what scanning does, and a
/// round scan button that turns into a check once a pass filled the form.
class _ScanCard extends StatelessWidget {
  const _ScanCard({required this.filled, required this.onTap});

  /// What the last boarding pass filled in, or null before one was scanned.
  final String? filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final title = filled == null ? 'Scan boarding pass' : 'Filled from boarding pass';
    final subtitle = filled ?? 'Fills the route, flight and date for you';
    Widget swap(Widget child) => AnimatedSwitcher(
      duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
      switchInCurve: Motion.pop,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: child,
    );

    return Semantics(
      container: true,
      button: true,
      label: '$title, $subtitle',
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: Motion.medium,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.tintOver(c.accent, 0.07),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.accent.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              _BarcodeArt(sweeping: filled == null),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.bodyStrong),
                    const SizedBox(height: 2),
                    Text(subtitle, style: t.small.copyWith(color: c.text2)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                child: swap(
                  Icon(
                    filled == null ? Icons.qr_code_scanner_rounded : Icons.check_rounded,
                    key: ValueKey(filled == null),
                    size: 19,
                    color: c.onAccent,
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

/// A small paper barcode, with a scan line sweeping across it until a pass is read.
class _BarcodeArt extends StatefulWidget {
  const _BarcodeArt({required this.sweeping});

  final bool sweeping;

  @override
  State<_BarcodeArt> createState() => _BarcodeArtState();
}

class _BarcodeArtState extends State<_BarcodeArt> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_BarcodeArt old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.sweeping && !Motion.reduced(context)) {
      if (!_sweep.isAnimating) unawaited(_sweep.repeat(reverse: true));
    } else {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 64,
      height: 48,
      child: CustomPaint(
        painter: _BarcodePainter(sweep: _sweep, line: widget.sweeping && !Motion.reduced(context) ? context.c.accent : null),
      ),
    ),
  );
}

class _BarcodePainter extends CustomPainter {
  _BarcodePainter({required this.sweep, required this.line}) : super(repaint: sweep);

  final Animation<double> sweep;
  final Color? line;

  static const _paper = Color(0xFFF3F1EA);
  static const _ink = Color(0xFF121314);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)), Paint()..color = _paper);
    // The `repeating-linear-gradient` bars of the Capacitor app: 2px ink, 1px gap, 1px ink, 2px gap.
    final ink = Paint()..color = _ink;
    const inset = 7.0;
    for (var x = inset; x < size.width - inset; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, inset, 2, size.height - inset * 2), ink);
      if (x + 4 <= size.width - inset) canvas.drawRect(Rect.fromLTWH(x + 3, inset, 1, size.height - inset * 2), ink);
    }
    final color = line;
    if (color == null) return;
    final y = inset + (size.height - inset * 2) * Curves.easeInOut.transform(sweep.value);
    canvas.drawRect(
      Rect.fromLTWH(3, y - 1, size.width - 6, 2),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
  }

  @override
  bool shouldRepaint(_BarcodePainter old) => old.line != line;
}

/// "or fill in the details", between two hairlines.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget rule() => Expanded(child: Container(height: 1, color: c.line));
    return ExcludeSemantics(
      child: Row(
        children: [
          rule(),
          const SizedBox(width: 12),
          Text('or fill in the details', style: context.t.caption.copyWith(color: c.text3, fontSize: 12)),
          const SizedBox(width: 12),
          rule(),
        ],
      ),
    );
  }
}

/// Swaps From and To; its arrows turn half a turn, with a pop, each time.
class _SwapButton extends StatelessWidget {
  const _SwapButton({required this.turns, required this.onTap});

  final int turns;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: 'Swap airports',
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        semanticLabel: 'Swap airports',
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.surface2,
            shape: BoxShape.circle,
            border: Border.all(color: c.line),
          ),
          child: AnimatedRotation(
            turns: turns / 2,
            duration: Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 460),
            curve: Motion.pop,
            child: Icon(Icons.swap_horiz_rounded, color: c.text),
          ),
        ),
      ),
    );
  }
}

/// Glows in the accent for a moment each time [trigger] changes: the fields
/// a boarding pass just filled in.
class _FillGlow extends StatefulWidget {
  const _FillGlow({required this.trigger, required this.child});

  final int? trigger;
  final Widget child;

  @override
  State<_FillGlow> createState() => _FillGlowState();
}

class _FillGlowState extends State<_FillGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400), value: 1);

  @override
  void didUpdateWidget(_FillGlow old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && widget.trigger != null && !Motion.reduced(context)) unawaited(_glow.forward(from: 0));
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.c.accent;
    return AnimatedBuilder(
      animation: _glow,
      child: widget.child,
      builder: (context, child) {
        final strength = 1 - Motion.out.transform(_glow.value);
        if (strength <= 0) return child!;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.5 * strength),
                blurRadius: 22 * strength,
                spreadRadius: 1,
              ),
            ],
          ),
          child: child,
        );
      },
    );
  }
}

/// A date and time, picked with the phone's calendar and clock: tap the
/// date or the time to change it, or the empty field to pick both. Optional
/// ones can be cleared.
///
/// The time is a reading of a clock, not a moment: only its year to minute
/// count, and what it picks comes in a UTC [DateTime], which carries them
/// without shifting them. Which clock is the [zone]'s to say.
class DateTimeField extends StatelessWidget {
  const DateTimeField({super.key, required this.label, required this.value, required this.fallback, required this.onChanged, this.zone});

  final String label;
  final DateTime? value;

  /// Where the pickers start when there is no [value].
  final DateTime fallback;
  final ValueChanged<DateTime?> onChanged;

  /// Under the date and time: the time zone they read in, usually a [ZoneButton].
  final Widget? zone;

  Future<void> _pick(BuildContext context, {bool date = true, bool time = true}) async {
    var picked = value ?? fallback;
    if (date) {
      final day = await showDatePicker(
        context: context,
        initialDate: DateTime(picked.year, picked.month, picked.day),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (day == null || !context.mounted) return;
      picked = DateTime.utc(day.year, day.month, day.day, picked.hour, picked.minute);
    }
    if (time) {
      final clock = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: picked.hour, minute: picked.minute),
      );
      if (!context.mounted) return;
      if (clock != null) picked = DateTime.utc(picked.year, picked.month, picked.day, clock.hour, clock.minute);
    }
    onChanged(DateTime.utc(picked.year, picked.month, picked.day, picked.hour, picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final time = value;
    final localizations = MaterialLocalizations.of(context);
    final dateText = time == null ? null : DateFormat.yMMMEd().format(time);
    final clockText = time == null
        ? null
        : localizations.formatTimeOfDay(
            TimeOfDay(hour: time.hour, minute: time.minute),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          );

    Widget part(String text, {required VoidCallback onTap, required String hint, bool mono = false}) => Semantics(
      container: true,
      button: true,
      label: '$label, $hint',
      value: text,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.96,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(10)),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono ? t.mono(size: 15, weight: FontWeight.w500) : t.smallStrong,
          ),
        ),
      ),
    );

    final Widget picked = dateText == null || clockText == null
        ? Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              container: true,
              button: true,
              label: '$label, pick a date and time',
              onTap: () => _pick(context),
              excludeSemantics: true,
              child: Pressable(
                onTap: () => _pick(context),
                scale: 0.97,
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 36,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.event_outlined, size: 19, color: c.text3),
                      const SizedBox(width: 8),
                      Text('Pick a date and time', style: t.small.copyWith(color: c.textMuted)),
                    ],
                  ),
                ),
              ),
            ),
          )
        : Row(
            children: [
              Flexible(
                child: part(dateText, hint: 'date', onTap: () => _pick(context, time: false)),
              ),
              const SizedBox(width: 8),
              part(clockText, hint: 'time', mono: true, onTap: () => _pick(context, date: false)),
            ],
          );

    return InputDecorator(
      isEmpty: false,
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.fromLTRB(12, 14, 4, 10),
        suffixIcon: time == null
            ? null
            : IconButton(
                tooltip: 'Clear ${label.replaceAll(' (optional)', '').toLowerCase()}',
                onPressed: () => onChanged(null),
                icon: Icon(Icons.close_rounded, size: 20, color: c.text3),
              ),
      ),
      child: zone == null
          ? picked
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                picked,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerLeft, child: zone),
              ],
            ),
    );
  }
}
