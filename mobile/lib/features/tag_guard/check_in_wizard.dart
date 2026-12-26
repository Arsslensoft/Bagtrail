import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import 'checks.dart';
import 'confirm_sent.dart';
import 'i18n.dart';
import 'models.dart';
import 'reminders.dart';
import 'seal.dart';
import 'send.dart';
import 'settings.dart';
import 'store.dart';
import 'wizard/arrival_language.dart';
import 'wizard/guard_trip.dart';
import 'wizard/progress.dart';
import 'wizard/step_bags.dart';
import 'wizard/step_desk.dart';
import 'wizard/step_details.dart';
import 'wizard/step_photos.dart';
import 'wizard/step_seal.dart';
import 'wizard/step_send.dart';
import 'wizard/wizard_shell.dart';

/// Each step's key and name, in order.
const _steps = [
  (key: 'bags', label: 'Bags'),
  (key: 'photos', label: 'Photos'),
  (key: 'details', label: 'Details'),
  (key: 'home-seal', label: 'Seal at home'),
  (key: 'desk', label: 'Desk'),
  (key: 'seal', label: 'Seal'),
  (key: 'send', label: 'Send'),
];

/// Leaves a tag guard wizard for the trip's tag guard page.
void exitToGuard(BuildContext context, String tripId) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.guard(tripId));
  }
}

/// A trip that is gone: says so, with the way home.
class GuardTripMissing extends StatelessWidget {
  const GuardTripMissing({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    onBack: () => context.go(Routes.home),
    children: [
      const SizedBox(height: 12),
      Notice(message: 'Trip not found.', tone: NoticeTone.error, actionLabel: 'Go back', onAction: () => context.go(Routes.home)),
    ],
  );
}

/// Tag guard for checking bags in, one step at a time. At home: the bags,
/// their photos and details, sealed there. At the desk, with no camera
/// needed: the desk, the tag numbers and weights, then the seal and sending
/// it. Starts where the traveller left off.
class CheckInWizard extends ConsumerWidget {
  const CheckInWizard({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    if (trip == null) return const GuardTripMissing();
    return _CheckInFlow(tripId: tripId);
  }
}

class _CheckInFlow extends ConsumerStatefulWidget {
  const _CheckInFlow({required this.tripId});

  final String tripId;

  @override
  ConsumerState<_CheckInFlow> createState() => _CheckInFlowState();
}

class _CheckInFlowState extends ConsumerState<_CheckInFlow> {
  late int _step;
  int _direction = 1;
  late List<String> _selected;
  late final TextEditingController _desk;
  SealPhase _phase = SealPhase.idle;
  bool _sending = false;

  /// What the traveller should know about the last send, when it isn't marked as sent.
  String? _sendNote;
  String? _error;

  String get _tripId => widget.tripId;

  /// Kept from the start, for [dispose], where `ref` can no longer be read.
  late final GuardStore _store;

  @override
  void initState() {
    super.initState();
    _store = ref.read(guardStoreProvider);
    final (:luggages, :record, trip: _) = ref.read(guardTripProvider(_tripId));
    _step = startingStep(record, [for (final luggage in luggages) luggage.id]);
    _selected = [
      ...(record.selected ?? [for (final bag in checkedBags(luggages, record)) bag.luggage.id]),
    ];
    _desk = TextEditingController(text: record.desk?.desk ?? '');
  }

  @override
  void dispose() {
    // However the wizard closes, the system's back gesture too, the desk number typed stays. It is saved once the
    // tree is done unmounting: a write rebuilds what shows the record, which can't be marked for building now.
    final typed = _typedDesk;
    scheduleMicrotask(() => _saveDeskNumber(typed));
    _desk.dispose();
    super.dispose();
  }

  void _exit() {
    _saveDeskNumber(_typedDesk);
    exitToGuard(context, _tripId);
  }

  void _go(int to) {
    // Leaving a field saves what was typed in it, before the step goes.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _error = null;
      _direction = to > _step ? 1 : -1;
      _step = to;
    });
  }

  /// Saves what the first step holds: the bags picked.
  void _saveBagsStep() {
    final saved = _store.getGuardRecord(_tripId).selected ?? const [];
    final same = _selected.length == saved.length && _selected.every(saved.contains);
    if (!same) _store.selectBags(_tripId, _selected);
  }

  /// The desk number typed, or null for none.
  String? get _typedDesk {
    final typed = _desk.text.trim();
    return typed.isEmpty ? null : typed;
  }

  /// Saves [deskNumber] as the desk's, and nothing of where the phone is.
  void _saveDeskNumber(String? deskNumber) {
    final record = _store.getGuardRecord(_tripId);
    if (currentSeal(record) != null || deskNumber == record.desk?.desk) return;
    _store.updateDesk(_tripId, desk: deskNumber);
  }

  /// Saves the desk number and where the desk is, when the desk step is left
  /// for the seal: the fix [found] there only while it is fresh ([deskFixToKeep]).
  void _saveDesk(GeoFix? found) {
    final record = _store.getGuardRecord(_tripId);
    if (currentSeal(record) != null) return;
    final desk = record.desk;
    final location = deskFixToKeep(record, found, now: ref.read(clockProvider)());
    if (_typedDesk != desk?.desk || location?.at != desk?.location?.at) {
      _store.updateDesk(_tripId, desk: _typedDesk, location: location);
    }
  }

  Future<void> _back() async {
    if (_step == 0) {
      _exit();
      return;
    }
    final seal = currentSeal(_store.getGuardRecord(_tripId));
    if (seal != null && _step <= sealStep) {
      final confirmed = await showConfirmSheet(
        context,
        title: 'Make changes?',
        message: "The seal stays in the record's history, so anyone can see what changed. You'll seal and send a new version afterwards.",
        confirmLabel: 'Make changes',
        destructive: false,
        icon: Icons.lock_open_rounded,
      );
      if (!confirmed || !mounted) return;
      _store.unseal(_tripId);
      setState(() => _phase = SealPhase.idle);
      _go(isHomeSeal(seal) ? 1 : deskStep);
      return;
    }
    // Going back is not going on to the seal: where the phone is stays out of the record.
    if (_step == deskStep) _saveDeskNumber(_typedDesk);
    _go(_step - 1);
  }

  /// Leaves the seal made at home for the desk. It stays in the history, signed, and the desk's seal follows it.
  void _toDesk() {
    final seal = currentSeal(_store.getGuardRecord(_tripId));
    if (seal != null && isHomeSeal(seal)) _store.unseal(_tripId, reason: 'desk');
    setState(() => _phase = SealPhase.idle);
    _go(deskStep);
  }

  Future<void> _seal(Trip trip, List<Luggage> luggages, {String? stage}) async {
    setState(() {
      _error = null;
      _phase = SealPhase.sealing;
    });
    final reduced = Motion.reduced(context);
    try {
      await ref.read(guardSenderProvider).sealAndSign(trip, luggages, stage: stage);
      // Long enough to see the seal close before the way on opens.
      if (!reduced) await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) setState(() => _phase = SealPhase.done);
    } on Object catch (err) {
      if (!mounted) return;
      setState(() {
        _phase = SealPhase.idle;
        _error = err is GuardRecordError ? err.message : 'Could not seal the record.';
      });
    }
  }

  Future<void> _send(Trip trip, List<Luggage> luggages, TrustedContact? contact, Lang lang, Rect? origin) async {
    setState(() {
      _sending = true;
      _sendNote = null;
      _error = null;
    });
    try {
      final note = await sendAndAsk(
        context,
        ref,
        () => ref.read(guardSenderProvider).sendRecord(trip, luggages, contact, lang, origin: origin).whenComplete(_sent),
        contact: contact,
      );
      if (mounted) setState(() => _sendNote = note);
    } on Object catch (err) {
      debugPrint('Could not send the record: ${err.runtimeType}');
      if (mounted) setState(() => _error = err is GuardRecordError ? err.message : 'Could not send the record.');
    }
  }

  /// The share sheet is closed: what is asked after it isn't work in progress.
  void _sent() {
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _setReminders(bool on) async {
    final reminders = ref.read(guardRemindersProvider);
    if (on) {
      final ok = await reminders.enableReminders();
      if (!ok) {
        ref.read(guardSettingsStoreProvider).updateGuardSettings(reminders: false);
        if (mounted) setState(() => _error = "Your phone didn't allow reminders. You can turn them on in its settings.");
      }
    } else {
      await reminders.disableReminders();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:trip, :luggages, :record) = ref.watch(guardTripProvider(_tripId));
    if (trip == null) return const GuardTripMissing();
    final settings = ref.watch(guardSettingsProvider);
    // Where the phone is, asked only at the desk: never at home.
    final location = _step >= deskStep ? ref.watch(deskLocationProvider(_tripId)) : null;
    final lang = ref.watch(arrivalLanguageProvider(_tripId));
    final fix = location?.fix;
    final seal = currentSeal(record);
    final bags = checkedBags(luggages, record);
    final blockers = sealBlockers(luggages, record);

    late final Widget content;
    var dock = <Widget>[];
    Widget next(String label, VoidCallback? onPressed, {IconData? icon, bool primary = true}) => Expanded(
      child: primary
          ? AppButton(label: label, icon: icon, large: true, expand: true, onPressed: onPressed)
          : AppButton.secondary(label: label, icon: icon, large: true, expand: true, onPressed: onPressed),
    );

    if (luggages.isEmpty) {
      content = EmptyState(
        scene: Ill.bagsEmpty,
        title: 'No bags in this trip',
        body: 'Add your bags to the trip first, then record the checked ones here at the desk.',
        actions: [AppButton.secondary(label: 'Back to trip', onPressed: () => context.go(Routes.trip(_tripId)))],
      );
    } else {
      switch (_step) {
        case 0:
          content = StepBags(
            luggages: luggages,
            selected: _selected,
            onToggle: (id) =>
                setState(() => _selected = _selected.contains(id) ? _selected.where((x) => x != id).toList() : [..._selected, id]),
          );
          final count = _selected.length;
          dock = [
            next(
              count == 0 ? 'Pick at least one bag' : 'Next: photos of $count bag${count == 1 ? '' : 's'}',
              count == 0
                  ? null
                  : () {
                      _saveBagsStep();
                      _go(1);
                    },
            ),
          ];
        case 1:
          content = StepPhotos(tripId: _tripId, bags: bags, fix: null);
          dock = [next('Next: details', () => _go(2))];
        case 2:
          content = StepDetails(tripId: _tripId, bags: bags);
          dock = [next('Next: seal at home', () => _go(homeSealStep))];
        case homeSealStep:
          final home = seal != null && isHomeSeal(seal) ? seal : (seal == null ? standingHomeSeal(record) : null);
          content = StepSeal(
            bags: bags,
            warnings: const [],
            blockers: blockers,
            suggestions: homeSuggestions(luggages, record),
            seal: home,
            phase: _phase,
            title: 'Seal it before you leave',
            body: 'Sealing here fingerprints your bags as they leave home, and your phone signs the fingerprint, so any later change to the record shows. Nothing leaves your phone.',
            sealedBody:
                'Your bags are recorded as they left home. At the desk you only type or scan the tag numbers and weights, then seal again.',
          );
          final busy = _phase == SealPhase.sealing;
          dock = home != null
              ? [next('Next: at the desk', busy ? null : _toDesk, icon: Icons.arrow_forward_rounded)]
              : [
                  next('Skip', _phase != SealPhase.idle ? null : () => _go(deskStep), primary: false),
                  next(
                    'Seal and sign',
                    blockers.isNotEmpty || _phase != SealPhase.idle ? null : () => _seal(trip, luggages, stage: homeStage),
                    icon: Icons.lock_outline_rounded,
                  ),
                ];
        case deskStep:
          content = StepDesk(
            tripId: _tripId,
            bags: bags,
            desk: _desk,
            location: location ?? const Locating(),
            onRetryLocation: () => ref.read(deskLocationProvider(_tripId).notifier).retry(),
            fix: fix,
          );
          final all = bags.every((b) => (b.evidence.tagNumber ?? '').isNotEmpty);
          dock = [
            next(all ? 'Next: seal' : 'Seal now, add stubs later', () {
              _saveDesk(fix);
              _go(sealStep);
            }),
          ];
        case sealStep:
          final distance = location is LocationFound ? location.distance : null;
          content = StepSeal(
            bags: bags,
            warnings: runChecks(trip, luggages, record, distance),
            blockers: blockers,
            suggestions: sealSuggestions(luggages, record),
            seal: seal,
            phase: _phase,
          );
          final busy = _phase == SealPhase.sealing;
          dock = [
            if (seal != null)
              next('Next: send it', busy ? null : () => _go(sendStep), icon: Icons.send_rounded)
            else
              next(
                'Seal and sign',
                blockers.isNotEmpty || _phase != SealPhase.idle ? null : () => _seal(trip, luggages),
                icon: Icons.lock_outline_rounded,
              ),
          ];
        default:
          content = StepSend(
            seal: seal,
            settings: settings,
            onSaveContact: (contact) => ref.read(guardSettingsStoreProvider).updateGuardSettings(contact: contact),
            busy: _sending,
            note: _sendNote,
            onSend: (origin) => _send(trip, luggages, settings.contact, lang, origin),
            onReminders: _setReminders,
          );
          dock = [next('Done', _exit, primary: (seal?.sharedAt ?? '').isNotEmpty)];
      }
    }

    final flight = trip.flightNumber;
    return WizardShell(
      title: 'Check-in',
      subtitle: '${trip.name}${flight != null && flight.isNotEmpty ? ' · $flight' : ''}',
      steps: [for (final step in _steps) step.label],
      current: _step,
      direction: _direction,
      viewKey: luggages.isEmpty ? 'empty' : _steps[_step].key,
      onBack: _back,
      onExit: _exit,
      dock: dock,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: _error == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Notice(message: _error!, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
                  ),
          ),
          content,
        ],
      ),
    );
  }
}
