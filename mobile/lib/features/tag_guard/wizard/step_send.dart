import 'package:flutter/material.dart';

import '../../../ui/ui.dart';
import '../../../utils/share_file.dart';
import '../../../utils/trip_time.dart';
import '../contact_form.dart';
import '../models.dart';
import '../settings.dart';
import 'wizard_shell.dart';

/// Step 7: the record goes out as a file through the share sheet, before you leave the desk.
class StepSend extends StatefulWidget {
  const StepSend({
    super.key,
    required this.seal,
    required this.settings,
    required this.onSaveContact,
    required this.busy,
    required this.note,
    required this.onSend,
    required this.onReminders,
  });

  final Seal? seal;
  final GuardSettings settings;
  final ValueChanged<TrustedContact> onSaveContact;
  final bool busy;

  /// Why the last send isn't marked as sent, when the traveller should know.
  final String? note;

  /// Opens the share sheet with the report; the argument is where it points from on iPad.
  final ValueChanged<Rect?> onSend;
  final ValueChanged<bool> onReminders;

  @override
  State<StepSend> createState() => _StepSendState();
}

class _StepSendState extends State<StepSend> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final contact = widget.settings.contact;
    final seal = widget.seal;
    final sent = seal?.sharedAt;
    final firstName = contact?.name.trim().split(RegExp(r'\s+')).first ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: Motion.slow,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: sent == null
              ? const SizedBox(width: double.infinity)
              : const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Rise(child: Center(child: Illustration(Ill.success, height: 150))),
                ),
        ),
        const StepIntro(
          title: 'Send it before you leave the desk',
          body: 'Email it today to someone you trust, and to yourself. Someone else then has it if your phone is lost or taken, and the mail server puts its own date on it: the times in the record are only your phone’s.',
        ),
        Rise(
          child: StepCard(
            child: AnimatedSize(
              duration: Motion.medium,
              curve: Motion.out,
              alignment: Alignment.topCenter,
              child: !_editing
                  ? Row(
                      children: [
                        const IconTile(icon: Icons.person_outline_rounded),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(contact?.name ?? 'Someone you trust', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong),
                              Text(
                                contact == null ? 'Add a name for the message to greet' : 'The message greets them by name',
                                style: t.small.copyWith(color: c.text2),
                              ),
                            ],
                          ),
                        ),
                        AppButton.quiet(label: contact == null ? 'Add' : 'Change', onPressed: () => setState(() => _editing = true)),
                      ],
                    )
                  : ContactForm(
                      initial: contact,
                      onSave: (next) {
                        widget.onSaveContact(next);
                        setState(() => _editing = false);
                      },
                      onCancel: () => setState(() => _editing = false),
                    ),
            ),
          ),
        ),
        if (sent != null) ...[
          const SizedBox(height: 14),
          Rise(
            index: 1,
            child: Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: AnimatedCheck(checked: true, size: 20, color: c.success),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sent at ${formatClock(sent)}.${(seal?.sentTo ?? '').isNotEmpty ? ' A copy went to ${seal!.sentTo}.' : ''}',
                      style: t.small.copyWith(color: c.success),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (widget.note case final note?) ...[const SizedBox(height: 14), Notice(message: note)],
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: Builder(
            builder: (origin) => AppButton(
              label: widget.busy
                  ? 'Preparing the file…'
                  : firstName.isNotEmpty
                  ? '${sent != null ? 'Send again to' : 'Send to'} $firstName'
                  : (sent != null ? 'Send again' : 'Send the record'),
              icon: Icons.send_rounded,
              large: true,
              expand: true,
              busy: widget.busy,
              onPressed: seal == null || _editing ? null : () => widget.onSend(shareOrigin(origin)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Rise(
          index: 3,
          child: Text(
            'It goes as one file, with your photos and videos in it, and your phone asks which app to send it with. If it is too large for email, send the file with another app and email the message on its own: it has the fingerprint.',
            style: t.small.copyWith(color: c.text2),
          ),
        ),
        const SizedBox(height: 14),
        Rise(
          index: 4,
          child: SwitchRow(
            icon: Icons.notifications_none_rounded,
            title: 'Remind me to check my tags when I land',
            value: widget.settings.reminders == true,
            onChanged: widget.onReminders,
          ),
        ),
      ],
    );
  }
}
