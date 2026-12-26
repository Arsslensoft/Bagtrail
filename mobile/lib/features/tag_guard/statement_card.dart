import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../ui/ui.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/trip_time.dart';
import 'checks.dart';
import 'events.dart' show jsNumberString;
import 'i18n.dart';
import 'seal.dart';
import 'store.dart';
import 'wizard/guard_trip.dart';

/// `2026-10-13 08:12`, in UTC: the one clock everyone at a border reads alike.
String _utc(String iso) {
  final time = parseIso(iso);
  return time == null ? iso : isoString(time).substring(0, 16).replaceFirst('T', ' ');
}

/// The card's own colours: dark ink on white whatever the app's scheme, so
/// it reads like a printed statement under an officer's torch.
abstract final class _Ink {
  static const paper = Color(0xFFFFFFFF);
  static const text = Color(0xFF111111);
  static const body = Color(0xFF222222);
  static const small = Color(0xFF444444);
  static const muted = Color(0xFF666666);
  static const chip = Color(0xFFEEEEEE);
  static const chipText = Color(0xFF333333);
  static const rule = Color(0xFFDDDDDD);
  static const border = Color(0xFFBBBBBB);
}

/// Shows the statement card over everything, in [lang] at first.
Future<void> showStatementCard(BuildContext context, {required String tripId, required Lang lang}) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => StatementCard(tripId: tripId, lang: lang),
    ),
  );
}

/// A statement a traveller stopped by police or customs can show: dark text
/// on white, large, in the local language with the English under it. Arabic
/// reads right to left.
class StatementCard extends ConsumerStatefulWidget {
  const StatementCard({super.key, required this.tripId, required this.lang});

  final String tripId;

  /// The language at the border the trip lands at.
  final Lang lang;

  @override
  ConsumerState<StatementCard> createState() => _StatementCardState();
}

class _StatementCardState extends ConsumerState<StatementCard> {
  late Lang _lang = widget.lang;

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final english = _lang == Lang.en;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: _Ink.paper),
      child: Scaffold(
        backgroundColor: _Ink.paper,
        body: Semantics(
          label: 'Statement card',
          explicitChildNodes: true,
          scopesRoute: true,
          namesRoute: true,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, padding.top + 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: _LanguagePicker(value: _lang, onChanged: (lang) => setState(() => _lang = lang)),
                    ),
                    const SizedBox(width: 8),
                    _CloseButton(onPressed: _close),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(22, 14, 22, padding.bottom + 24),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AnimatedSwitcher(
                              duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
                              child: _Statement(key: ValueKey(_lang), tripId: widget.tripId, lang: _lang, big: true),
                            ),
                            if (!english) ...[
                              const SizedBox(height: 26),
                              const Divider(color: _Ink.rule, thickness: 2, height: 2),
                              const SizedBox(height: 16),
                              Text(
                                'ENGLISH',
                                style: TextStyle(
                                  fontFamily: uiFont,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.72,
                                  color: _Ink.muted,
                                ),
                                semanticsLabel: 'English',
                              ),
                              const SizedBox(height: 4),
                              _Statement(tripId: widget.tripId, lang: Lang.en, big: false),
                            ],
                            const SizedBox(height: 28),
                            _PaperButton(label: 'Close', onPressed: _close),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The statement in one language: big for the local one, small for the English under it.
class _Statement extends ConsumerWidget {
  const _Statement({super.key, required this.tripId, required this.lang, required this.big});

  final String tripId;
  final Lang lang;
  final bool big;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:trip, :luggages, :record) = ref.watch(guardTripProvider(tripId));
    final s = emergencyStrings(lang);
    final seal = currentSeal(record) ?? record.seals.lastOrNull;
    // Only who the traveller said the message went to: a contact in the settings, or a message app that opened,
    // says nothing about whether anyone holds a copy.
    final sentTo = seal?.sentTo;
    final pass = tripBoardingPass(luggages);
    final bags = checkedBags(luggages, record);
    final flight = pass?.flight ?? trip?.flightNumber ?? '';
    // The day by the clock where the flight leaves, as the airport files it.
    final date =
        flightDate(trip?.departureAt, zone: trip?.departureZone, phone: ref.watch(phoneZoneProvider)) ??
        pass?.dayLabel(now: ref.watch(clockProvider)()) ??
        '';
    final airport = pass?.fromAirport ?? trip?.fromAirportCode?.toUpperCase() ?? '';

    final size = big ? 19.0 : 14.0;
    TextStyle style({bool strong = false, Color? color}) => TextStyle(
      fontFamily: uiFont,
      fontSize: size,
      height: 1.45,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      color: color ?? (big ? _Ink.text : _Ink.small),
    );
    Widget para(String text, {bool strong = false}) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(text, style: style(strong: strong)),
    );

    return Directionality(
      textDirection: isRtl(lang) ? TextDirection.rtl : TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              s.title,
              style: TextStyle(fontFamily: uiFont, fontSize: big ? 26 : 17, height: 1.2, fontWeight: FontWeight.w800, color: _Ink.text),
            ),
          ),
          para(s.innocent, strong: true),
          if (seal != null) para(s.recorded(time: _utc(seal.sealedAt))),
          if (seal != null) para(s.fingerprint(fingerprint: shortFingerprint(seal.sha256))),
          if (sentTo != null && sentTo.isNotEmpty) para(s.copySentTo(name: sentTo)),
          if (bags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.myBags, style: style(strong: true, color: _Ink.text)),
                  for (final RecordedBag(:luggage, :evidence) in bags)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${luggage.name}: ${s.tagNumber} '),
                            TextSpan(
                              // Kept on one line: a tag number read across two is easily misread.
                              text: (evidence.tagNumber ?? '').isNotEmpty
                                  ? formatBaggageTag(evidence.tagNumber!).replaceAll(' ', _noBreak)
                                  : '—',
                              style: TextStyle(fontFamily: monoFont, fontWeight: FontWeight.w600, fontSize: size * 0.95),
                            ),
                            if (evidence.weightKg case final kg?) TextSpan(text: ' · ${s.weight} ${jsNumberString(kg)} kg'),
                          ],
                        ),
                        style: style(color: big ? _Ink.body : _Ink.small),
                      ),
                    ),
                ],
              ),
            ),
          para(s.showRecord),
          if (flight.isNotEmpty && airport.isNotEmpty) para(s.cctv(flight: flight, date: date, airport: airport)),
          para(s.rights, strong: true),
        ],
      ),
    );
  }
}

/// The languages the card comes in, as chips that scroll sideways.
class _LanguagePicker extends StatefulWidget {
  const _LanguagePicker({required this.value, required this.onChanged});

  final Lang value;
  final ValueChanged<Lang> onChanged;

  @override
  State<_LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<_LanguagePicker> {
  final _picked = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The card opens in the local language, which may be far along the row: bring its chip into view.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  @override
  void didUpdateWidget(_LanguagePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: true));
  }

  void _reveal({required bool animate}) {
    final chip = _picked.currentContext;
    if (!mounted || chip == null) return;
    Scrollable.ensureVisible(
      chip,
      alignment: 0.5,
      duration: animate && !Motion.reduced(context) ? Motion.medium : Duration.zero,
      curve: Motion.out,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Language',
    explicitChildNodes: true,
    child: SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, language) in languages.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              _LanguageChip(
                key: language.code == widget.value ? _picked : null,
                name: language.name,
                on: language.code == widget.value,
                onTap: () => widget.onChanged(language.code),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _LanguageChip extends StatelessWidget {
  const _LanguageChip({super.key, required this.name, required this.on, required this.onTap});

  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    void pick() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: name,
      onTap: pick,
      excludeSemantics: true,
      child: Pressable(
        onTap: pick,
        haptic: false,
        scale: 0.94,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? _Ink.text : _Ink.chip, borderRadius: BorderRadius.circular(18)),
          child: Text(
            name,
            style: TextStyle(fontFamily: uiFont, fontSize: 13.5, fontWeight: FontWeight.w600, color: on ? _Ink.paper : _Ink.chipText),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Close',
    child: Pressable(
      onTap: onPressed,
      semanticLabel: 'Close',
      scale: 0.92,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(color: _Ink.chip, shape: BoxShape.circle),
        child: const Icon(Icons.close_rounded, color: _Ink.text),
      ),
    ),
  );
}

/// An outlined button in the card's own ink.
class _PaperButton extends StatelessWidget {
  const _PaperButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    onTap: onPressed,
    excludeSemantics: true,
    child: Pressable(
      onTap: onPressed,
      scale: 0.98,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _Ink.paper,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _Ink.border),
        ),
        child: Text(
          label,
          style: const TextStyle(fontFamily: uiFont, fontSize: 16, fontWeight: FontWeight.w600, color: _Ink.text),
        ),
      ),
    ),
  );
}

/// A space that never breaks a line.
const _noBreak = '\u00a0';
