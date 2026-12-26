import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../ui/ui.dart';
import '../../utils/share_file.dart';
import 'cctv.dart';
import 'compose.dart';
import 'store.dart';
import 'wizard/guard_trip.dart';

/// Hands text to the share sheet. True when the traveller picked an app
/// for it, false when they closed the sheet or the phone doesn't say.
/// Tests replace it.
typedef TextSharer = Future<bool> Function(String title, String text, {Rect? origin});

Future<bool> _shareWithSheet(String title, String text, {Rect? origin}) async {
  final result = await SharePlus.instance.share(ShareParams(title: title, subject: title, text: text, sharePositionOrigin: origin));
  return result.status == ShareResultStatus.success;
}

final textSharerProvider = Provider<TextSharer>((ref) => _shareWithSheet);

/// Opens the letter asking for the footage to be kept.
Future<void> showCctvSheet(BuildContext context, {required String tripId}) => showAppSheet<void>(context, (_) => CctvSheet(tripId: tripId));

/// The letter asking the airline and airports to keep their footage, ready
/// to send by email, through the share sheet, or copied.
class CctvSheet extends ConsumerStatefulWidget {
  const CctvSheet({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<CctvSheet> createState() => _CctvSheetState();
}

class _CctvSheetState extends ConsumerState<CctvSheet> {
  ({String text, bool ok})? _note;
  final _shareKey = GlobalKey();

  /// How the letter left the app, until the traveller says it was sent: `email` or `copy`.
  String? _unconfirmed;

  /// Notes in the record that the CCTV was asked for, which the report then says. Only once the letter went: the
  /// share sheet handed it to an app, or the traveller said they sent it.
  void _log(String via) => ref.read(guardStoreProvider).logCctvRequest(widget.tripId, via);

  /// Opens the letter in the mail app, as a draft with no one to send it to yet: that is not sending it, so the
  /// traveller is asked once they have.
  Future<void> _email(String subject, String body) async {
    if (await ref.read(externalLinksProvider).openExternal(mailtoUrl(subject, body))) {
      if (mounted) {
        setState(() {
          _unconfirmed = 'email';
          _note = (text: 'Your mail app opened with the letter. Add their addresses and send it there.', ok: true);
        });
      }
    } else if (mounted) {
      setState(() => _note = (text: 'No mail app opened. Share the letter or copy it instead.', ok: false));
    }
  }

  Future<void> _share(String subject, String body) async {
    final origin = _shareKey.currentContext == null ? null : shareOrigin(_shareKey.currentContext!);
    try {
      if (await ref.read(textSharerProvider)(subject, body, origin: origin)) _sent('share');
    } on Object catch (err) {
      // No share sheet, or it failed: copying still works.
      debugPrint('Could not share the CCTV request: $err');
    }
  }

  Future<void> _copy(String subject, String body) async {
    try {
      await Clipboard.setData(ClipboardData(text: '$subject\n\n$body'));
      setState(() {
        _unconfirmed = 'copy';
        _note = (text: 'Copied. Paste it into an email or the airline’s web form.', ok: true);
      });
    } on Object {
      setState(() => _note = (text: 'Could not copy. Select the text and copy it.', ok: false));
    }
  }

  /// Notes the request, and says so.
  void _sent(String via) {
    _log(via);
    if (!mounted) return;
    setState(() {
      _unconfirmed = null;
      _note = (text: 'Noted in your record: you asked for the footage to be kept.', ok: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final (:trip, :luggages, :record) = ref.watch(guardTripProvider(widget.tripId));
    if (trip == null) return const AppSheet(title: 'Ask for the CCTV to be kept');
    final (:subject, :body) = cctvRequest(trip, luggages, record, now: ref.watch(clockProvider)(), phone: ref.watch(phoneZoneProvider));
    final note = _note;

    return AppSheet(
      title: 'Ask for the CCTV to be kept',
      subtitle: 'Airports record over their footage within weeks. Send this today.',
      icon: Icons.videocam_outlined,
      actions: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton(
              label: 'Write the email',
              icon: Icons.mail_outline_rounded,
              large: true,
              expand: true,
              onPressed: () => _email(subject, body),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  key: _shareKey,
                  child: AppButton.secondary(
                    label: 'Share',
                    icon: Icons.ios_share_rounded,
                    expand: true,
                    onPressed: () => _share(subject, body),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton.secondary(label: 'Copy', icon: Icons.copy_rounded, expand: true, onPressed: () => _copy(subject, body)),
                ),
              ],
            ),
          ],
        ),
      ],
      children: [
        Text(
          "Send it to your airline's customer relations or baggage team, and to the operator of each airport: their contact pages list an email or form for data protection or CCTV requests. Keep their replies.",
          style: t.small.copyWith(color: c.text2),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: note == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        Icon(
                          note.ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                          size: 18,
                          color: note.ok ? c.success : c.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(note.text, style: t.small.copyWith(color: note.ok ? c.success : c.danger)),
                        ),
                        if (_unconfirmed case final via?) ...[
                          const SizedBox(width: 8),
                          AppButton.quiet(label: 'I sent it', onPressed: () => _sent(via)),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Semantics(
          container: true,
          label: 'The letter',
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.line),
            ),
            child: SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(text: subject, style: t.smallStrong.copyWith(fontSize: 13.5)),
                  const TextSpan(text: '\n\n'),
                  TextSpan(text: body),
                ],
              ),
              style: t.small.copyWith(fontSize: 13.5, height: 1.55, color: c.textBody),
            ),
          ),
        ),
      ],
    );
  }
}
