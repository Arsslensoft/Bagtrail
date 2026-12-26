import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/share_file.dart';
import '../scan/barcode_scanner.dart';
import 'arrival.dart';
import 'cctv_sheet.dart';
import 'check_in_wizard.dart' show GuardTripMissing, exitToGuard;
import 'checks.dart';
import 'confirm_sent.dart';
import 'events.dart' show jsNumberString;
import 'guard_photos.dart';
import 'models.dart';
import 'send.dart';
import 'settings.dart';
import 'sign.dart';
import 'statement_card.dart';
import 'store.dart';
import 'wizard/arrival_language.dart';
import 'wizard/details.dart';
import 'wizard/guard_trip.dart';
import 'wizard/step_desk.dart' show TagNumberFormatter, tagDigits, validateTagScan;
import 'wizard/wizard_shell.dart';

/// What the carousel shows: the bags, one bag's check-in photos to compare,
/// the checks on a bag being collected, a bag collected, or what to do when
/// something is wrong.
sealed class _View {
  const _View();

  String get key;
}

class _List extends _View {
  const _List();

  @override
  String get key => 'list';
}

class _Compare extends _View {
  const _Compare(this.bagId);

  final String bagId;

  @override
  String get key => 'compare:$bagId';
}

class _Check extends _View {
  const _Check(this.bagId);

  final String bagId;

  @override
  String get key => 'check:$bagId';
}

class _Collected extends _View {
  const _Collected(this.bagId);

  final String bagId;

  @override
  String get key => 'collected:$bagId';
}

class _Report extends _View {
  const _Report(this.bagId, this.outcome);

  final String bagId;
  final ArrivalOutcome outcome;

  @override
  String get key => 'report:$bagId:${outcome.json}';
}

/// How each outcome reads on the bag's card (`STATUS`).
const _status = {
  ArrivalOutcome.match: 'Collected',
  ArrivalOutcome.notMyBag: 'Its tag is on another bag',
  ArrivalOutcome.noTag: 'Arrived without its tag',
  ArrivalOutcome.missing: 'Not arrived',
  ArrivalOutcome.tampered: 'Opened or a different weight',
};

/// The heading over what to do (`REPORT_TITLES`).
const _reportTitles = {
  ArrivalOutcome.notMyBag: "Your tag is on a bag that isn't yours",
  ArrivalOutcome.noTag: 'Your bag arrived without its tag',
  ArrivalOutcome.missing: "Your bag hasn't arrived",
  ArrivalOutcome.tampered: 'Your bag may have been opened',
};

/// At the carousel: is the bag carrying my tag really my bag, and is it as
/// I left it? Checked before the traveller takes it to customs or talks to
/// anyone, and sealed at once. No camera here: the tag is scanned or typed,
/// and photos of the bag wait until after the airport.
class ArrivalWizard extends ConsumerWidget {
  const ArrivalWizard({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    if (trip == null) return const GuardTripMissing();
    return _ArrivalFlow(tripId: tripId);
  }
}

class _ArrivalFlow extends ConsumerStatefulWidget {
  const _ArrivalFlow({required this.tripId});

  final String tripId;

  @override
  ConsumerState<_ArrivalFlow> createState() => _ArrivalFlowState();
}

class _ArrivalFlowState extends ConsumerState<_ArrivalFlow> {
  _View _view = const _List();
  int _direction = 1;
  String? _notice;

  // What the traveller is recording for the bag being collected.
  ValueFrom _tagFrom = ValueFrom.scan;
  ClosureState? _closure;
  bool? _numberMatches;
  final _weight = TextEditingController();

  bool _sending = false;

  String get _tripId => widget.tripId;
  GuardStore get _store => ref.read(guardStoreProvider);
  String _now() => isoString(ref.read(clockProvider)());

  @override
  void initState() {
    super.initState();
    _weight.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  void _show(_View next, [int direction = 1]) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _direction = direction;
      _view = next;
    });
  }

  void _exit() => exitToGuard(context, _tripId);

  /// Seals and signs the carousel checks as they stand, in the background: checks made one after another share a seal.
  void _seal() => unawaited(ref.read(guardSignerProvider).signRest(_tripId));

  void _report(List<Luggage> luggages, ArrivalOutcome outcome, RecordedBag bag, [ArrivalCheck? details]) {
    HapticFeedback.heavyImpact();
    _store.addArrivalCheck(
      _tripId,
      ArrivalCheck(
        at: _now(),
        outcome: outcome,
        luggageId: bag.luggage.id,
        scannedTag: details?.scannedTag,
        tagFrom: details?.tagFrom,
        weightKg: details?.weightKg,
        weightFrom: details?.weightFrom,
        closureIntact: details?.closureIntact,
        closureState: details?.closureState,
        closureNumberMatches: details?.closureNumberMatches,
      ),
    );
    _seal();
    _show(_Report(bag.luggage.id, outcome));
  }

  Future<void> _scan(List<Luggage> luggages) async {
    final code = await scanBarcode(
      context,
      title: "Scan the bag's tag",
      subtitle: 'The barcode on the airline tag attached to the bag',
      hint: 'Aim at the barcode on the bag tag',
      mode: ScanMode.bagTag,
      validate: validateTagScan,
    );
    final digits = code == null ? null : tagDigits(code.value);
    if (digits == null || !mounted) return;
    _findTag(luggages, digits, ValueFrom.scan);
  }

  /// Asks for the tag's number, for when scanning isn't wanted or doesn't work.
  Future<void> _type(List<Luggage> luggages) async {
    final digits = await showAppSheet<String>(context, (sheet) => const _TypeTagSheet());
    if (digits == null || !mounted) return;
    _findTag(luggages, digits, ValueFrom.typed);
  }

  void _findTag(List<Luggage> luggages, String digits, ValueFrom from) {
    final bag = findBagByTag(luggages, _store.getGuardRecord(_tripId), digits);
    if (bag != null) {
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _notice = null;
        _tagFrom = from;
      });
      _show(_Compare(bag.luggage.id));
    } else {
      unawaited(HapticFeedback.heavyImpact());
      _store.addArrivalCheck(_tripId, ArrivalCheck(at: _now(), outcome: ArrivalOutcome.notYours, scannedTag: digits, tagFrom: from));
      // Sealed like every other check: a swapped tag is what tag guard is for.
      _seal();
      setState(
        () => _notice =
            "${formatBaggageTag(digits)} isn't one of your tags. If that bag looks like yours, its tag may have been swapped: report it at the baggage desk before you leave.",
      );
    }
  }

  void _startCheck(String bagId) {
    _closure = null;
    _numberMatches = null;
    _weight.text = '';
    _show(_Check(bagId));
  }

  /// Whether what was seen of the seal says the bag was opened.
  bool get _sealOff => _closure == ClosureState.broken || _closure == ClosureState.missing || _numberMatches == false;

  /// The weight typed, or read off a photo, when it is one.
  double? get _kg {
    final kg = parseWeight(_weight.text);
    return kg != null && !kg.isNaN ? kg : null;
  }

  ArrivalCheck _checkFor(RecordedBag bag, ArrivalOutcome outcome) {
    final closure = bag.evidence.closure != null ? _closure : null;
    return ArrivalCheck(
      at: _now(),
      outcome: outcome,
      luggageId: bag.luggage.id,
      scannedTag: bag.evidence.tagNumber,
      tagFrom: _tagFrom,
      weightKg: _kg,
      weightFrom: _kg != null ? ValueFrom.typed : null,
      closureIntact: closure == null ? null : closure == ClosureState.intact,
      closureState: closure,
      closureNumberMatches: closure == ClosureState.intact && (bag.evidence.closure?.number ?? '').isNotEmpty ? _numberMatches : null,
    );
  }

  void _collect(List<Luggage> luggages, RecordedBag bag) {
    HapticFeedback.mediumImpact();
    _store.addArrivalCheck(_tripId, _checkFor(bag, ArrivalOutcome.match));
    _seal();
    _show(_Collected(bag.luggage.id));
  }

  Future<void> _send(Trip trip, List<Luggage> luggages, Rect? origin) async {
    setState(() => _sending = true);
    final contact = ref.read(guardSettingsProvider).contact;
    final lang = ref.read(arrivalLanguageProvider(_tripId));
    try {
      final note = await sendAndAsk(
        context,
        ref,
        () => ref.read(guardSenderProvider).sendRecord(trip, luggages, contact, lang, origin: origin).whenComplete(_sent),
        contact: contact,
      );
      if (note != null && mounted) showAppSnack(context, note);
    } on Object catch (err) {
      debugPrint('Could not send the record: ${err.runtimeType}');
      if (mounted) showAppSnack(context, err is GuardRecordError ? err.message : 'Could not send the record.');
    }
  }

  /// The share sheet is closed: what is asked after it isn't work in progress.
  void _sent() {
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final (:trip, :luggages, :record) = ref.watch(guardTripProvider(_tripId));
    if (trip == null) return const GuardTripMissing();
    final bags = taggedBags(luggages, record);
    RecordedBag? bagById(String id) => bags.where((b) => b.luggage.id == id).firstOrNull;
    final collected = bags.where((b) => lastArrivalFor(record, b.luggage.id)?.outcome == ArrivalOutcome.match).length;

    var view = _view;
    // A bag no longer in the record (its stub removed, say) goes back to the list.
    final viewBag = switch (view) {
      _Compare(:final bagId) || _Check(:final bagId) || _Collected(:final bagId) || _Report(:final bagId) => bagById(bagId),
      _List() => null,
    };
    if (view is! _List && viewBag == null) view = const _List();

    late final Widget content;
    var dock = <Widget>[];
    Widget wide(Widget button) => Expanded(child: button);

    if (bags.isEmpty) {
      content = const EmptyState(
        scene: Ill.arrival,
        title: 'Nothing to check yet',
        body: 'Record your checked bags and their claim stubs at the check-in desk first. Their tag numbers are what you check at the carousel.',
      );
    } else {
      switch (view) {
        case _List():
          content = _BagList(
            bags: bags,
            record: record,
            collected: collected,
            notice: _notice,
            onDismissNotice: () => setState(() => _notice = null),
            onCctv: () => showCctvSheet(context, tripId: _tripId),
            onNoTag: (bag) => _report(luggages, ArrivalOutcome.noTag, bag),
            onMissing: (bag) => _report(luggages, ArrivalOutcome.missing, bag),
          );
          dock = [
            wide(
              AppButton.secondary(
                label: 'Type it',
                icon: Icons.keyboard_outlined,
                large: true,
                expand: true,
                onPressed: () => _type(luggages),
              ),
            ),
            wide(
              AppButton(
                label: "Scan a bag's tag",
                icon: Icons.qr_code_scanner_rounded,
                large: true,
                expand: true,
                onPressed: () => _scan(luggages),
              ),
            ),
          ];
        case _Compare():
          final bag = viewBag!;
          content = _CompareBag(bag: bag);
          dock = [
            wide(
              AppButton.danger(
                label: "No, it isn't",
                large: true,
                expand: true,
                onPressed: () => _report(luggages, ArrivalOutcome.notMyBag, bag),
              ),
            ),
            wide(AppButton(label: "Yes, it's mine", large: true, expand: true, onPressed: () => _startCheck(bag.luggage.id))),
          ];
        case _Check():
          final bag = viewBag!;
          final kg = parseWeight(_weight.text);
          final saved = bag.evidence.weightKg ?? bag.evidence.homeWeightKg;
          final gap = kg != null && !kg.isNaN && saved != null ? kg - saved : null;
          final off = gap != null && gap.abs() >= weightGapKg;
          content = _CheckBag(
            bag: bag,
            closure: _closure,
            onClosure: (state) {
              HapticFeedback.selectionClick();
              setState(() {
                _closure = state;
                if (state != ClosureState.intact) _numberMatches = null;
              });
            },
            numberMatches: _numberMatches,
            onNumberMatches: (matches) {
              HapticFeedback.selectionClick();
              setState(() => _numberMatches = matches);
            },
            weight: _weight,
            gap: off ? gap : null,
          );
          dock = [
            wide(
              AppButton.danger(
                label: 'Report it',
                large: true,
                expand: true,
                onPressed: _sealOff || off
                    ? () => _report(luggages, ArrivalOutcome.tampered, bag, _checkFor(bag, ArrivalOutcome.tampered))
                    : null,
              ),
            ),
            wide(
              AppButton(
                label: 'Collected',
                large: true,
                expand: true,
                onPressed: kg != null && kg.isNaN ? null : () => _collect(luggages, bag),
              ),
            ),
          ];
        case _Collected():
          final bag = viewBag!;
          final remaining = bags.length - collected;
          content = _CollectedBag(
            bag: bag,
            remaining: remaining,
            send: currentSeal(record) == null
                ? null
                : _SendCard(record: record, busy: _sending, onSend: (origin) => _send(trip, luggages, origin)),
          );
          dock = [
            wide(
              AppButton(
                label: remaining > 0 ? 'Next bag' : 'Done',
                large: true,
                expand: true,
                onPressed: () => remaining > 0 ? _show(const _List(), -1) : _exit(),
              ),
            ),
          ];
        case _Report(:final outcome):
          final bag = viewBag!;
          content = _ReportBag(
            bag: bag,
            outcome: outcome,
            onCard: () => showStatementCard(context, tripId: _tripId, lang: ref.read(arrivalLanguageProvider(_tripId))),
            onCctv: () => showCctvSheet(context, tripId: _tripId),
            send: currentSeal(record) == null
                ? null
                : _SendCard(record: record, busy: _sending, onSend: (origin) => _send(trip, luggages, origin)),
          );
          dock = [
            wide(AppButton.secondary(label: 'Back to my bags', large: true, expand: true, onPressed: () => _show(const _List(), -1))),
          ];
      }
    }

    return WizardShell(
      viewKey: bags.isEmpty ? 'empty' : view.key,
      direction: _direction,
      onBack: () => view is _List ? _exit() : _show(const _List(), -1),
      dock: dock,
      child: content,
    );
  }
}

/// The trip's tagged bags, with how each one's last check went.
class _BagList extends StatelessWidget {
  const _BagList({
    required this.bags,
    required this.record,
    required this.collected,
    required this.notice,
    required this.onDismissNotice,
    required this.onCctv,
    required this.onNoTag,
    required this.onMissing,
  });

  final List<RecordedBag> bags;
  final GuardRecord record;
  final int collected;
  final String? notice;
  final VoidCallback onDismissNotice;
  final VoidCallback onCctv;
  final ValueChanged<RecordedBag> onNoTag;
  final ValueChanged<RecordedBag> onMissing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Rise(child: Center(child: Illustration(Ill.arrival, height: 150))),
        const SizedBox(height: 8),
        const StepIntro(
          title: 'At the carousel',
          body: 'Before you take a bag to customs or talk to anyone, scan or type its tag number and check the bag itself is yours. No photos here: add them once you have left the airport.',
        ),
        if (currentSeal(record) == null) ...[
          const Notice(message: "This record isn't sealed yet. You can still check tags."),
          const SizedBox(height: 12),
        ],
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: notice == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Notice(
                    message: notice!,
                    tone: NoticeTone.warning,
                    actionLabel: 'Ask for the CCTV',
                    onAction: onCctv,
                    onClose: onDismissNotice,
                  ),
                ),
        ),
        Row(
          children: [
            Expanded(
              child: ProgressBar(value: bags.isEmpty ? 0 : collected / bags.length, color: c.success, semanticLabel: 'Collected'),
            ),
            const SizedBox(width: 12),
            Text(
              '$collected/${bags.length} collected',
              style: t.mono(size: 13, weight: FontWeight.w500, color: c.text3),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final (i, bag) in bags.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          Rise(
            index: i + 1,
            child: _BagRow(bag: bag, last: lastArrivalFor(record, bag.luggage.id), onNoTag: onNoTag, onMissing: onMissing),
          ),
        ],
      ],
    );
  }
}

class _BagRow extends StatelessWidget {
  const _BagRow({required this.bag, required this.last, required this.onNoTag, required this.onMissing});

  final RecordedBag bag;
  final ArrivalCheck? last;
  final ValueChanged<RecordedBag> onNoTag;
  final ValueChanged<RecordedBag> onMissing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final outcome = last?.outcome;
    final status = outcome == null || outcome == ArrivalOutcome.notYours ? null : _status[outcome];
    final alarm = outcome != null && alarming.contains(outcome);
    final matched = outcome == ArrivalOutcome.match;
    final photo = bag.evidence.photos.where((p) => p.kind == PhotoKind.bag).firstOrNull;
    return StepCard(
      label: bag.luggage.name,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      borderColor: alarm ? c.dangerSolid.withValues(alpha: 0.4) : (matched ? c.success.withValues(alpha: 0.35) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (photo != null)
                PhotoThumb(photo: photo, alt: '${bag.luggage.name} as recorded', size: 56)
              else
                SizedBox(
                  width: 56,
                  child: Center(child: BagGlyph(color: hexColor(bag.luggage.color), size: 44)),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bag.luggage.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
                    Text(
                      formatBaggageTag(bag.evidence.tagNumber!),
                      style: t.mono(size: 14, weight: FontWeight.w500, color: c.text2),
                    ),
                    if (status != null)
                      Text(status, style: t.smallStrong.copyWith(color: alarm ? c.danger : (matched ? c.success : c.warn))),
                  ],
                ),
              ),
              if (matched) AnimatedCheck(checked: true, size: 26, color: c.success),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            children: [
              AppButton.quiet(label: 'No tag on it', onPressed: () => onNoTag(bag)),
              AppButton.quiet(label: "Didn't arrive", onPressed: () => onMissing(bag)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The tag is theirs: the bag's check-in photos, to see that the bag is too.
class _CompareBag extends StatelessWidget {
  const _CompareBag({required this.bag});

  final RecordedBag bag;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final evidence = bag.evidence;
    final photos = evidence.photos.where((p) => p.kind == PhotoKind.bag || p.kind == PhotoKind.closure).toList();
    final closure = evidence.closure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepIntro(
          title: 'This is the tag for ${bag.luggage.name}',
          body: 'The tag is yours. Before you take the bag, check that the bag is yours too.',
        ),
        if (photos.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = photos.length == 1 ? 1 : 2;
              final size = (constraints.maxWidth - 10 * (columns - 1)) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (i, photo) in photos.indexed)
                    Rise(
                      index: i,
                      child: PhotoThumb(photo: photo, alt: '${bag.luggage.name} as recorded', size: size),
                    ),
                ],
              );
            },
          )
        else
          Container(
            height: 140,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.line),
            ),
            child: BagGlyph(color: hexColor(bag.luggage.color), size: 72, wobble: true),
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (evidence.weightKg case final kg?)
              Pill(label: '${jsNumberString(kg)} kg at check-in', icon: Icons.scale_outlined, color: c.text2)
            else if (evidence.homeWeightKg case final kg?)
              Pill(label: '${jsNumberString(kg)} kg at home', icon: Icons.scale_outlined, color: c.text2),
            if (closure != null) Pill(label: 'Seal ${closure.number ?? ''}'.trim(), icon: Icons.lock_outline_rounded, color: c.text2),
          ],
        ),
        if ((evidence.marks ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(evidence.marks!, style: t.body.copyWith(color: c.textBody)),
        ],
        const SizedBox(height: 24),
        Semantics(header: true, child: Text('Is this bag yours?', style: t.headline)),
      ],
    );
  }
}

/// The quick checks on a bag being collected: its seal and its weight. No camera.
class _CheckBag extends StatelessWidget {
  const _CheckBag({
    required this.bag,
    required this.closure,
    required this.onClosure,
    required this.numberMatches,
    required this.onNumberMatches,
    required this.weight,
    required this.gap,
  });

  final RecordedBag bag;
  final ClosureState? closure;
  final ValueChanged<ClosureState> onClosure;
  final bool? numberMatches;
  final ValueChanged<bool> onNumberMatches;
  final TextEditingController weight;

  /// How far the weight is off the one recorded before, when that is worth raising.
  final double? gap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final evidence = bag.evidence;
    final recorded = evidence.closure;
    final number = recorded?.number ?? '';
    final kg = parseWeight(weight.text);
    final gap = this.gap;
    final saved = evidence.weightKg ?? evidence.homeWeightKg;
    final opened = closure == ClosureState.broken || closure == ClosureState.missing || numberMatches == false;
    Widget choice(String label, bool selected, VoidCallback onPressed, {bool danger = false}) => Expanded(
      child: selected
          ? (danger
                ? AppButton.danger(label: label, expand: true, onPressed: onPressed)
                : AppButton(label: label, expand: true, onPressed: onPressed))
          : AppButton.secondary(label: label, expand: true, onPressed: onPressed),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepIntro(
          title: 'Is ${bag.luggage.name} as you left it?',
          body: 'Quick, and before you take it to customs or talk to anyone. If something is off, report it before you leave the baggage hall.',
        ),
        if (recorded != null) ...[
          StepCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('The seal on the zips', style: t.bodyStrong),
                const SizedBox(height: 12),
                SegmentedControl<ClosureState?>(
                  semanticLabel: 'The seal on ${bag.luggage.name}',
                  value: closure,
                  onChanged: (state) {
                    if (state != null) onClosure(state);
                  },
                  options: const [
                    SegmentOption(ClosureState.intact, 'Unbroken'),
                    SegmentOption(ClosureState.broken, 'Broken'),
                    SegmentOption(ClosureState.missing, 'Missing'),
                  ],
                ),
                AnimatedSize(
                  duration: Motion.medium,
                  curve: Motion.out,
                  alignment: Alignment.topCenter,
                  child: closure == ClosureState.intact && number.isNotEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Does it still read no. $number?', style: t.bodyStrong),
                              const SizedBox(height: 10),
                              Row(
                                spacing: 8,
                                children: [
                                  choice('Yes', numberMatches == true, () => onNumberMatches(true)),
                                  choice('No, another number', numberMatches == false, () => onNumberMatches(false), danger: true),
                                ],
                              ),
                            ],
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                AnimatedSize(
                  duration: Motion.medium,
                  curve: Motion.out,
                  alignment: Alignment.topCenter,
                  child: opened
                      ? const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Notice(
                            tone: NoticeTone.error,
                            message:
                                "Don't open the bag. Take it to your airline's baggage desk and report it before you go through customs.",
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        StepCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Weight now', style: t.bodyStrong),
              const SizedBox(height: 2),
              Text("If there's a scale nearby, or you carry a luggage scale.", style: t.small.copyWith(color: c.text2)),
              const SizedBox(height: 12),
              TextField(
                controller: weight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: t.mono(size: 17, weight: FontWeight.w600),
                decoration: InputDecoration(
                  labelText: 'Weight now in kilograms',
                  hintText: saved != null ? jsNumberString(saved) : '23.4',
                  prefixIcon: const Icon(Icons.scale_outlined),
                  suffixText: 'kg',
                  errorText: kg != null && kg.isNaN ? 'Enter the weight in kilograms.' : null,
                ),
              ),
              AnimatedSize(
                duration: Motion.medium,
                curve: Motion.out,
                alignment: Alignment.topCenter,
                child: gap == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Notice(
                          tone: NoticeTone.warning,
                          message:
                              "That's ${gap.abs().toStringAsFixed(1)} kg ${gap > 0 ? 'more' : 'less'} than ${evidence.weightKg != null ? 'at check-in' : 'at home'}. Don't open it alone: report it at your airline's baggage desk first.",
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Asks for a bag tag's ten digits, typed off the tag.
class _TypeTagSheet extends StatefulWidget {
  const _TypeTagSheet();

  @override
  State<_TypeTagSheet> createState() => _TypeTagSheetState();
}

class _TypeTagSheetState extends State<_TypeTagSheet> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String? get _digits => tagDigits(_field.text);

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final digits = _digits;
    void done() {
      if (digits != null) Navigator.of(context).pop(digits);
    }

    return AppSheet(
      title: "Type the bag's tag number",
      subtitle: 'The ten digits under the barcode on the tag',
      icon: Icons.keyboard_outlined,
      actions: [AppButton(label: 'Check this tag', large: true, expand: true, onPressed: digits == null ? null : done)],
      children: [
        TextField(
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [TagNumberFormatter()],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => done(),
          style: t.mono(size: 19, weight: FontWeight.w600).copyWith(letterSpacing: 1.4),
          decoration: const InputDecoration(labelText: 'Tag number', hintText: '0 000 000000'),
        ),
      ],
    );
  }
}

/// A bag collected: a check that pops in, and how many are left.
class _CollectedBag extends StatefulWidget {
  const _CollectedBag({required this.bag, required this.remaining, required this.send});

  final RecordedBag bag;
  final int remaining;

  /// Sends the record with the checks, once every bag is here; null while it isn't sealed.
  final Widget? send;

  @override
  State<_CollectedBag> createState() => _CollectedBagState();
}

class _CollectedBagState extends State<_CollectedBag> {
  @override
  void initState() {
    super.initState();
    // All of them: a moment to enjoy.
    if (widget.remaining == 0) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? celebrate(context) : null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final all = widget.remaining == 0;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          if (all)
            const Rise(child: Illustration(Ill.success, height: 190))
          else
            Rise(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: Motion.reduced(context) ? 1 : 0.6, end: 1),
                duration: const Duration(milliseconds: 520),
                curve: Motion.pop,
                builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(color: c.tintOver(c.success, 0.14), borderRadius: BorderRadius.circular(32)),
                  child: Center(child: AnimatedCheck(checked: true, size: 50, color: c.success, strokeWidth: 5)),
                ),
              ),
            ),
          const SizedBox(height: 20),
          Rise(
            index: 1,
            child: Semantics(
              header: true,
              child: Text('${widget.bag.luggage.name} collected', textAlign: TextAlign.center, style: t.title.copyWith(fontSize: 26)),
            ),
          ),
          const SizedBox(height: 8),
          Rise(
            index: 2,
            child: Text(
              all
                  ? 'All your bags are here. The checks are sealed and signed on your phone. Once you have left the airport, you can add photos of your bags in tag guard.'
                  : '${widget.remaining} bag${widget.remaining == 1 ? '' : 's'} still to collect.',
              textAlign: TextAlign.center,
              style: t.small.copyWith(color: c.text2),
            ),
          ),
          if (widget.send case final send? when all) ...[const SizedBox(height: 22), Rise(index: 3, child: send)],
        ],
      ),
    );
  }
}

/// The way to send the record again once carousel checks were added to it:
/// a file already sent stays as it was, so whoever holds it doesn't have them.
class _SendCard extends StatelessWidget {
  const _SendCard({required this.record, required this.busy, required this.onSend});

  final GuardRecord record;
  final bool busy;

  /// Opens the share sheet; the argument is where it points from on iPad.
  final ValueChanged<Rect?> onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final sent = (currentSeal(record)?.sharedAt ?? '').isNotEmpty;
    final behind = changedSinceSent(record);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          behind
              ? "The file you sent doesn't have these checks. Send the updated one today, so whoever holds it has them too."
              : sent
              ? 'The file you sent has these checks too.'
              : "This record hasn't been sent to anyone yet. Send it today, so someone else has a copy.",
          textAlign: TextAlign.center,
          style: t.small.copyWith(color: sent && !behind ? c.success : c.text2),
        ),
        if (!sent || behind) ...[
          const SizedBox(height: 10),
          Builder(
            builder: (origin) => AppButton.secondary(
              label: sent ? 'Send the updated file' : 'Send the record',
              icon: Icons.send_rounded,
              expand: true,
              busy: busy,
              onPressed: () => onSend(shareOrigin(origin)),
            ),
          ),
        ],
      ],
    );
  }
}

/// Something is wrong: what to do, step by step, and the papers that help.
class _ReportBag extends StatelessWidget {
  const _ReportBag({required this.bag, required this.outcome, required this.onCard, required this.onCctv, required this.send});

  final RecordedBag bag;
  final ArrivalOutcome outcome;
  final VoidCallback onCard;
  final VoidCallback onCctv;

  /// Sends the record with this check; null while it isn't sealed.
  final Widget? send;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final steps = reportSteps(outcome, bag.evidence.tagNumber!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: c.tintOver(c.dangerSolid, 0.14), borderRadius: BorderRadius.circular(18)),
              child: Icon(Icons.report_gmailerrorred_rounded, size: 30, color: c.danger),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Semantics(header: true, child: Text(_reportTitles[outcome] ?? '', style: t.headline)),
            ),
          ],
        ),
        const SizedBox(height: 18),
        for (final (i, step) in steps.indexed)
          Rise(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.tintOver(c.dangerSolid, 0.12), shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      style: t.mono(size: 12, weight: FontWeight.w600, color: c.danger),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(step, style: t.small.copyWith(color: c.textBody)),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          'This check is sealed and signed on your phone, with the time by its clock. Once you have left the airport, add photos of the bag and its seal in tag guard.',
          style: t.small.copyWith(color: c.text3),
        ),
        const SizedBox(height: 18),
        AppButton(label: 'Show the statement card', icon: Icons.gavel_rounded, expand: true, onPressed: onCard),
        const SizedBox(height: 8),
        AppButton.secondary(label: 'Ask for the CCTV to be kept', icon: Icons.videocam_outlined, expand: true, onPressed: onCctv),
        if (send case final send?) ...[const SizedBox(height: 18), send],
      ],
    );
  }
}
