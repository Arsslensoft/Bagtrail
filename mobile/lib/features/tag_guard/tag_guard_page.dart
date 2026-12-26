import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/share_file.dart';
import '../../utils/trip_time.dart';
import 'camera/camera_capture.dart';
import 'cctv_sheet.dart';
import 'check_in_wizard.dart' show GuardTripMissing;
import 'checks.dart';
import 'confirm_sent.dart';
import 'contact_form.dart';
import 'history_sheet.dart';
import 'later.dart';
import 'models.dart';
import 'photo_rules.dart';
import 'reminders.dart';
import 'seal.dart';
import 'send.dart';
import 'settings.dart';
import 'sign.dart';
import 'statement_card.dart';
import 'store.dart';
import 'tag_guard_card.dart';
import 'tidy.dart';
import 'wizard/arrival_language.dart';
import 'wizard/guard_trip.dart';

/// `13 Oct, 08:12` in the phone's locale and time zone.
String _when(String iso) {
  final time = parseIso(iso)?.toLocal();
  return time == null ? iso : '${DateFormat.MMMd().format(time)}, ${formatClock(iso)}';
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// Tag guard's home for a trip: where the record stands, and the way into each part.
class TagGuardPage extends ConsumerStatefulWidget {
  const TagGuardPage({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TagGuardPage> createState() => _TagGuardPageState();
}

class _TagGuardPageState extends ConsumerState<TagGuardPage> {
  bool _busy = false;

  /// What the camera photographs after the airport; it stays set while the camera closes.
  ({String bagId, PhotoKind kind})? _later;
  bool _cameraOpen = false;

  String get _tripId => widget.tripId;

  @override
  void initState() {
    super.initState();
    // The app was closed before it had signed everything.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && leftToSign(ref.read(guardRecordProvider(_tripId)))) unawaited(ref.read(guardSignerProvider).signRest(_tripId));
    });
  }

  void _snack(String message) {
    if (mounted) showAppSnack(context, message);
  }

  Future<void> _delete() => ref.read(guardCleanupProvider).deleteRecord(_tripId);

  Future<void> _sendRecord(Trip trip, List<Luggage> luggages, Rect? origin) =>
      _send((sender, contact) => sender.sendRecord(trip, luggages, contact, ref.read(arrivalLanguageProvider(_tripId)), origin: origin));

  /// Sends a record whose trip is gone.
  Future<void> _sendKept(Rect? origin) =>
      _send((sender, contact) => sender.sendKeptRecord(_tripId, contact, ref.read(arrivalLanguageProvider(_tripId)), origin: origin));

  Future<void> _send(Future<SendOutcome> Function(GuardSender sender, TrustedContact? contact) send) async {
    setState(() => _busy = true);
    final sender = ref.read(guardSenderProvider);
    final contact = ref.read(guardSettingsProvider).contact;
    try {
      final note = await sendAndAsk(context, ref, () => send(sender, contact).whenComplete(_idle), contact: contact);
      if (note != null) _snack(note);
    } on Object catch (err) {
      debugPrint('Could not send the record: ${err.runtimeType}');
      _snack(err is GuardRecordError ? err.message : 'Could not send the record.');
    }
  }

  /// The share sheet is closed: what is asked after it isn't work in progress.
  void _idle() {
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setReminders(bool on) async {
    final reminders = ref.read(guardRemindersProvider);
    if (on) {
      final ok = await reminders.enableReminders();
      if (!ok) {
        ref.read(guardSettingsStoreProvider).updateGuardSettings(reminders: false);
        _snack("Your phone didn't allow reminders. You can turn them on in its settings.");
      }
    } else {
      await reminders.disableReminders();
    }
  }

  Future<void> _keepLater(Trip trip, List<Luggage> luggages, CapturedMedia media) async {
    final later = _later;
    if (later == null) return;
    final photos = ref.read(laterPhotosProvider);
    try {
      if (later.kind == PhotoKind.stub) {
        await photos.addStubPhoto(trip, luggages, later.bagId, media);
      } else {
        await photos.addArrivalPhoto(_tripId, later.bagId, later.kind, media);
      }
    } on GuardRecordError catch (err) {
      _snack(err.message);
    }
  }

  void _editContact(TrustedContact? contact) => showAppSheet<void>(
    context,
    (sheet) => AppSheet(
      title: 'Trusted contact',
      icon: Icons.person_outline_rounded,
      children: [
        ContactForm(
          initial: contact,
          onSave: (next) {
            ref.read(guardSettingsStoreProvider).updateGuardSettings(contact: next);
            HapticFeedback.mediumImpact();
            Navigator.of(sheet).pop();
          },
          onCancel: () => Navigator.of(sheet).pop(),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final (:trip, :luggages, :record) = ref.watch(guardTripProvider(_tripId));
    if (trip == null) {
      if (!holdsEvidence(record)) return const GuardTripMissing();
      return _OrphanedRecord(record: record, busy: _busy, onSend: _sendKept, onDelete: _delete);
    }
    final settings = ref.watch(guardSettingsProvider);
    final hasData = record.bags.isNotEmpty || record.arrivals.isNotEmpty || record.seals.isNotEmpty;
    // Something wrong at the carousel, and no CCTV asked for yet.
    final problem =
        record.arrivals.any((a) => alarming.contains(a.outcome) || a.outcome == ArrivalOutcome.notYours) &&
        !record.events.any((e) => e.knownType == GuardEventType.cctvRequested);
    final contact = settings.contact;

    void checkIn() => context.push(Routes.checkIn(_tripId));
    void arrival() => context.push(Routes.arrival(_tripId));

    final flight = trip.flightNumber;
    return AppPage(
      onBack: () => context.canPop() ? context.pop() : context.go(Routes.trip(_tripId)),
      glow: hexColor(trip.color),
      actions: [
        if (hasData)
          ActionButtons(
            framed: true,
            semanticLabel: 'Tag guard options',
            actions: [
              AppAction(
                label: 'Delete record',
                icon: Icons.delete_outline_rounded,
                onSelect: () => unawaited(_delete()),
                confirm: const ActionConfirm(
                  title: 'Delete this record?',
                  message: 'Your bag photos, videos, tag numbers and carousel checks for this trip will be deleted from this phone. Copies you already sent are not affected.',
                  confirmLabel: 'Delete',
                ),
              ),
            ],
          ),
      ],
      children: [
        ToolHeader(
          icon: Icons.verified_user_outlined,
          title: 'Tag guard',
          subtitle: '${trip.name}${flight != null && flight.isNotEmpty ? ' · $flight' : ''}',
          heroTag: tagGuardHeroTag(_tripId),
        ),
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: Text(
            "Criminals sometimes move a traveller's airline tag onto a bag of drugs. Record your bags at home before you leave, then their tag numbers at the check-in desk: the record is sealed and signed on your phone, and you send it to someone you trust. If your tag is ever found on a bag that isn't yours, it can help show which bag was.",
            style: context.t.small.copyWith(color: context.c.text2),
          ),
        ),
        if (settings.photoNoteSeen != true) ...[
          const SizedBox(height: 16),
          Rise(
            index: 2,
            child: Notice(
              title: 'Photos and filming',
              icon: Icons.photo_camera_outlined,
              message: photoNote,
              actionLabel: 'Got it',
              onAction: () => ref.read(guardSettingsStoreProvider).updateGuardSettings(photoNoteSeen: true),
            ),
          ),
        ],
        if (problem) ...[
          const SizedBox(height: 16),
          Rise(
            index: 2,
            child: Notice(
              tone: NoticeTone.error,
              title: 'Something was wrong at the carousel',
              message: 'Ask the airline and both airports, in writing, to keep their CCTV and baggage records for your flight. Footage of who handled your bag is theirs to keep, not yours to film.',
              actionLabel: 'Ask for the CCTV',
              onAction: () => showCctvSheet(context, tripId: _tripId),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Rise(
          index: 3,
          child: NowBuilder(
            interval: const Duration(minutes: 1),
            builder: (context, now) => _RecordStatus(
              trip: trip,
              luggages: luggages,
              record: record,
              now: now,
              busy: _busy,
              onCheckIn: checkIn,
              onArrival: arrival,
              onSend: (origin) => _sendRecord(trip, luggages, origin),
            ),
          ),
        ),
        if (sealedAtDesk(record) || record.arrivals.any((a) => a.luggageId != null)) ...[
          const SizedBox(height: 16),
          Rise(
            index: 4,
            child: _AfterAirport(
              bags: checkedBags(luggages, record),
              record: record,
              onPhoto: (bagId, kind) => setState(() {
                _later = (bagId: bagId, kind: kind);
                _cameraOpen = true;
              }),
            ),
          ),
        ],
        CameraCapture(
          open: _cameraOpen && _later != null,
          onClose: () => setState(() => _cameraOpen = false),
          mode: CameraMode.photo,
          title: switch (_later) {
            final later? => '${luggages.where((l) => l.id == later.bagId).firstOrNull?.name ?? ''} · ${_laterLabels[later.kind]}',
            null => '',
          },
          hint: switch (_later?.kind) {
            PhotoKind.stub => 'Once you have left the airport: the claim stub, with its number readable. Keep people out of the frame.',
            PhotoKind.closure =>
              'Once you have left the airport: the seal on the zips, with its number readable. Keep people out of the frame.',
            _ => 'Once you have left the airport: the whole bag, as it came off the belt. Keep people out of the frame.',
          },
          onCapture: (media) => _keepLater(trip, luggages, media),
        ),
        const SizedBox(height: 16),
        for (final (i, row) in [
          LinkCard(
            icon: Icons.videocam_outlined,
            title: 'Ask for the CCTV to be kept',
            status: 'A letter to the airline and airports, ready to send',
            onTap: () => showCctvSheet(context, tripId: _tripId),
          ),
          LinkCard(
            icon: Icons.gavel_rounded,
            title: 'Statement card',
            status: 'Show it if police or customs stop you',
            onTap: () => showStatementCard(context, tripId: _tripId, lang: ref.read(arrivalLanguageProvider(_tripId))),
          ),
          LinkCard(
            icon: Icons.person_outline_rounded,
            title: 'Trusted contact',
            status: contact?.name ?? 'Not set: who the message with your record greets',
            onTap: () => _editContact(contact),
          ),
          _ReminderCard(value: settings.reminders == true, onChanged: _setReminders),
          LinkCard(
            icon: Icons.photo_camera_outlined,
            title: 'Photos and filming',
            status: 'What tag guard asks the camera for, and where',
            onTap: () => showPhotoRulesSheet(context),
          ),
          if (hasData)
            LinkCard(
              icon: Icons.history_rounded,
              title: 'History',
              status: '${_plural(record.seals.length, 'seal')} · ${_plural(record.events.length, 'change')}',
              onTap: () => showAppSheet<void>(context, (_) => HistorySheet(tripId: _tripId)),
            ),
        ].indexed) ...[if (i > 0) const SizedBox(height: 8), Rise(index: 4 + i, child: row)],
      ],
    );
  }
}

/// Where the record stands: sealed, with its fingerprint, signature and
/// whether it went out; or what is left to do at the desk.
class _RecordStatus extends StatelessWidget {
  const _RecordStatus({
    required this.trip,
    required this.luggages,
    required this.record,
    required this.now,
    required this.busy,
    required this.onCheckIn,
    required this.onArrival,
    required this.onSend,
  });

  final Trip trip;
  final List<Luggage> luggages;
  final GuardRecord record;
  final DateTime now;
  final bool busy;
  final VoidCallback onCheckIn;
  final VoidCallback onArrival;
  final ValueChanged<Rect?> onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final seal = currentSeal(record);
    final bags = checkedBags(luggages, record);
    final photos = bags.fold(0, (n, b) => n + b.evidence.photos.length);
    final videos = bags.fold(0, (n, b) => n + (b.evidence.videos ?? const []).length);
    final stubs = bags.where((b) => (b.evidence.tagNumber ?? '').isNotEmpty).length;
    final departure = parseIso(trip.departureAt);
    final departed = departure != null && now.isAfter(departure);

    final Widget body;
    if (seal != null && isHomeSeal(seal)) {
      body = Column(
        key: const ValueKey('home'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.home_outlined, size: 20, color: c.success),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(header: true, child: Text('Sealed at home ${_when(seal.sealedAt)}', style: t.headline)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(shortFingerprint(seal.sha256), style: t.mono(size: 18, weight: FontWeight.w500).copyWith(letterSpacing: 0.7)),
          const SizedBox(height: 4),
          Text(
            [_plural(bags.length, 'bag'), _plural(photos, 'photo'), if (videos > 0) _plural(videos, 'video')].join(' · '),
            style: t.small.copyWith(color: c.text2),
          ),
          const SizedBox(height: 12),
          _StatusLine(ok: isSigned(seal), text: signedLine(seal)),
          const SizedBox(height: 4),
          const _StatusLine(ok: false, text: 'At the desk: add the tag numbers and weights, then seal again.'),
          const SizedBox(height: 18),
          AppButton(label: 'Continue at the desk', icon: Icons.arrow_forward_rounded, large: true, expand: true, onPressed: onCheckIn),
        ],
      );
    } else if (seal != null) {
      final sharedAt = seal.sharedAt;
      final behind = changedSinceSent(record);
      body = Column(
        key: const ValueKey('sealed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.lock_rounded, size: 20, color: c.success),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(header: true, child: Text('Sealed ${_when(seal.sealedAt)}', style: t.headline)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(shortFingerprint(seal.sha256), style: t.mono(size: 18, weight: FontWeight.w500).copyWith(letterSpacing: 0.7)),
          const SizedBox(height: 4),
          Text(
            [
              _plural(bags.length, 'bag'),
              _plural(photos, 'photo'),
              if (videos > 0) _plural(videos, 'video'),
              if (seal.version > 1) 'version ${seal.version}',
            ].join(' · '),
            style: t.small.copyWith(color: c.text2),
          ),
          const SizedBox(height: 12),
          _StatusLine(ok: isSigned(seal), text: signedLine(seal)),
          const SizedBox(height: 4),
          _StatusLine(
            ok: sharedAt != null,
            text: sharedAt != null
                ? 'Sent ${_when(sharedAt)}${(seal.sentTo ?? '').isNotEmpty ? '. A copy went to ${seal.sentTo}' : ''}'
                : record.seals.any((s) => (s.sharedAt ?? '').isNotEmpty)
                ? 'This version is not sent yet. Send it again, so whoever holds your record has the latest.'
                : 'Not sent yet. Send it before you leave the desk.',
          ),
          if (behind) ...[
            const SizedBox(height: 4),
            const _StatusLine(
              ok: false,
              text: 'You added to the carousel checks after sending it. Send the updated file, so whoever holds it has them too.',
            ),
          ],
          const SizedBox(height: 18),
          AppButton(label: 'At the carousel', icon: Icons.qr_code_scanner_rounded, large: true, expand: true, onPressed: onArrival),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Builder(
                  builder: (origin) => AppButton.secondary(
                    label: behind ? 'Send the update' : (sharedAt != null ? 'Send again' : 'Send it now'),
                    icon: Icons.send_rounded,
                    expand: true,
                    busy: busy,
                    onPressed: () => onSend(shareOrigin(origin)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton.quiet(label: 'Make changes', expand: true, onPressed: onCheckIn),
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        key: const ValueKey('open'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bags.isEmpty) ...[const Center(child: Illustration(Ill.tagGuard, height: 170)), const SizedBox(height: 14)],
          Semantics(header: true, child: Text(bags.isNotEmpty ? 'Carry on' : 'Before you leave', style: t.headline)),
          const SizedBox(height: 6),
          Text(
            bags.isNotEmpty
                ? '${_plural(bags.length, 'bag')} picked · ${_plural(photos, 'photo')} · $stubs of ${bags.length} stub${bags.length == 1 ? '' : 's'}. Not sealed yet.'
                : 'At home, once your bags are packed: photograph each one open, closed with a numbered seal, and whole, then seal the record. At the desk, with no camera needed, add the tag numbers and weights, then seal and send.',
            style: t.small.copyWith(color: c.text2),
          ),
          if (bags.isNotEmpty) ...[
            const SizedBox(height: 14),
            ProgressBar(
              value: (bags.where((b) => b.evidence.photos.any((p) => p.kind == PhotoKind.bag)).length + stubs) / (bags.length * 2),
              semanticLabel: 'At the desk',
            ),
          ],
          const SizedBox(height: 18),
          AppButton(
            label: bags.isNotEmpty ? 'Continue' : 'Start at home',
            icon: Icons.luggage_outlined,
            large: true,
            expand: true,
            onPressed: onCheckIn,
          ),
          if (departed) ...[
            const SizedBox(height: 6),
            AppButton.quiet(label: 'Landed? Check tags at the carousel', expand: true, onPressed: onArrival),
          ],
        ],
      );
    }

    return Semantics(
      container: true,
      label: 'Where the record stands',
      explicitChildNodes: true,
      child: AnimatedContainer(
        duration: Motion.slow,
        curve: Motion.out,
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        decoration: BoxDecoration(
          color: seal != null ? c.tintOver(c.success, 0.06) : c.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: seal != null ? c.success.withValues(alpha: 0.3) : c.line),
        ),
        child: AnimatedSwitcher(duration: Motion.medium, child: body),
      ),
    );
  }
}

/// A line of status in green when done, amber when something is still to do.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = ok ? c.success : c.warn;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(ok ? Icons.check_circle_rounded : Icons.schedule_rounded, size: 16, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: context.t.smallStrong.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// The reminders switch, in a card like the rows around it.
class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.line),
      ),
      child: SwitchRow(
        icon: Icons.notifications_none_rounded,
        title: 'Reminders',
        subtitle: 'At the desk before departure, and when you land',
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

/// What each photo after the airport is called on its button and over the camera.
const _laterLabels = {PhotoKind.stub: 'Claim stub', PhotoKind.bag: 'Bag', PhotoKind.closure: 'Seal'};

/// Photos left for after the airport, where nobody restricts them: the
/// claim stub for the check-in record, and the bag and its seal for the
/// carousel check.
class _AfterAirport extends StatelessWidget {
  const _AfterAirport({required this.bags, required this.record, required this.onPhoto});

  final List<RecordedBag> bags;
  final GuardRecord record;
  final void Function(String bagId, PhotoKind kind) onPhoto;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final desk = sealedAtDesk(record);
    return Semantics(
      container: true,
      label: 'After the airport',
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('After the airport', style: t.headline)),
            const SizedBox(height: 4),
            Text(
              "Photos you didn't take inside, once you have left: they are added to the record and sealed again.",
              style: t.small.copyWith(color: c.text2),
            ),
            for (final bag in bags)
              if (_kinds(bag, desk) case final kinds when kinds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(bag.luggage.name, style: t.bodyStrong),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in kinds)
                      AppButton.secondary(
                        label: _laterLabels[kind]!,
                        icon: _taken(bag, kind) ? Icons.check_rounded : Icons.add_a_photo_outlined,
                        onPressed: () => onPhoto(bag.luggage.id, kind),
                      ),
                  ],
                ),
              ],
          ],
        ),
      ),
    );
  }

  /// The photos [bag] can still be given: its stub once sealed at the desk, the bag and its seal once checked at the carousel.
  List<PhotoKind> _kinds(RecordedBag bag, bool desk) {
    final checked = laterCheckIndex(record, bag.luggage.id) >= 0;
    return [if (desk) PhotoKind.stub, if (checked) PhotoKind.bag, if (checked && bag.evidence.closure != null) PhotoKind.closure];
  }

  bool _taken(RecordedBag bag, PhotoKind kind) {
    if (kind == PhotoKind.stub) return bag.evidence.photos.any((p) => p.kind == PhotoKind.stub);
    final check = record.arrivals.elementAtOrNull(laterCheckIndex(record, bag.luggage.id));
    return check?.laterPhotos?.any((p) => p.kind == kind) ?? false;
  }
}

/// A sealed record whose trip is gone from this phone: deleted here, or by
/// a phone it was shared with. It stays, as evidence: the traveller can see
/// where it stands, send it, read its history and delete it.
class _OrphanedRecord extends StatelessWidget {
  const _OrphanedRecord({required this.record, required this.busy, required this.onSend, required this.onDelete});

  final GuardRecord record;
  final bool busy;
  final ValueChanged<Rect?> onSend;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final seal = currentSeal(record) ?? record.seals.lastOrNull;
    final name = sealedTrip(record).name;
    return AppPage(
      onBack: () => context.canPop() ? context.pop() : context.go(Routes.home),
      actions: [
        ActionButtons(
          framed: true,
          semanticLabel: 'Tag guard options',
          actions: [
            AppAction(
              label: 'Delete record',
              icon: Icons.delete_outline_rounded,
              onSelect: () => unawaited(onDelete()),
              confirm: const ActionConfirm(
                title: 'Delete this record?',
                message: 'Your bag photos, videos, tag numbers and carousel checks for this trip will be deleted from this phone. Copies you already sent are not affected.',
                confirmLabel: 'Delete',
              ),
            ),
          ],
        ),
      ],
      children: [
        ToolHeader(icon: Icons.verified_user_outlined, title: 'Tag guard', subtitle: name.isNotEmpty ? name : null),
        const SizedBox(height: 16),
        const Notice(
          tone: NoticeTone.warning,
          title: 'The trip is gone',
          message: 'This trip is no longer on this phone: it was deleted here, or by someone it was shared with. Its sealed record is kept, with its photos and videos, until you delete it.',
        ),
        if (seal != null) ...[
          const SizedBox(height: 20),
          Semantics(header: true, child: Text('Sealed ${_when(seal.sealedAt)}', style: t.headline)),
          const SizedBox(height: 10),
          Text(shortFingerprint(seal.sha256), style: t.mono(size: 18, weight: FontWeight.w500).copyWith(letterSpacing: 0.7)),
          const SizedBox(height: 8),
          _StatusLine(ok: isSigned(seal), text: signedLine(seal)),
          const SizedBox(height: 18),
          Builder(
            builder: (origin) => AppButton(
              label: 'Save or send the file',
              busy: busy,
              icon: Icons.ios_share_rounded,
              large: true,
              expand: true,
              onPressed: () => onSend(shareOrigin(origin)),
            ),
          ),
        ],
        const SizedBox(height: 16),
        LinkCard(
          icon: Icons.history_rounded,
          title: 'History',
          status: '${_plural(record.seals.length, 'seal')} · ${_plural(record.events.length, 'change')}',
          onTap: () => showAppSheet<void>(context, (_) => HistorySheet(tripId: record.tripId)),
        ),
        const SizedBox(height: 8),
        Text(
          'Its report holds everything the record does, so you can keep it, or send it to someone you trust, before you delete it.',
          style: t.small.copyWith(color: c.text2),
        ),
      ],
    );
  }
}

/// The records kept after their trip went ([orphanedGuardRecordsProvider]),
/// each opening its tag guard page. Nothing when there are none. For a
/// screen that isn't a trip's, such as settings: a record whose trip is gone
/// can't be reached from the trip.
class KeptGuardRecords extends ConsumerWidget {
  const KeptGuardRecords({super.key, this.bottom = 0});

  /// The space below the list, when there is one.
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(orphanedGuardRecordsProvider);
    if (records.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, record) in records.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          LinkCard(
            icon: Icons.verified_user_outlined,
            title: switch (sealedTrip(record).name) {
              '' => 'Tag guard record',
              final name => 'Tag guard: $name',
            },
            status: 'Its trip is gone. Kept until you delete it',
            warn: true,
            onTap: () => context.push(Routes.guard(record.tripId)),
          ),
        ],
        SizedBox(height: bottom),
      ],
    );
  }
}
