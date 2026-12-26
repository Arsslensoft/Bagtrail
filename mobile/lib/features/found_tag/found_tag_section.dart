import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../../ui/ui.dart';
import 'found_tag_form_sheet.dart';
import 'found_tag_qr_sheet.dart';
import 'store.dart';
import 'types.dart';

/// The bag's "if found" tag on the "Tag & pass" tab: make it, print it and
/// change what a finder reads.
class FoundTagSection extends ConsumerWidget {
  const FoundTagSection({super.key, required this.luggageId});

  final String luggageId;

  /// Asks what to put on the tag, keeps it, and shows it ready to print.
  Future<void> _edit(BuildContext context, WidgetRef ref, FoundTag? tag) async {
    final store = ref.read(foundTagStoreProvider);
    final last = store.latest;
    final fields = await showAppSheet<FoundTagFields>(
      context,
      (_) => FoundTagFormSheet(
        initial: tag,
        // The owner's own details are the same on every bag.
        defaults: FoundTagFields(
          label: ref.read(luggageProvider(luggageId))?.name ?? '',
          ownerName: last?.ownerName ?? '',
          phone: last?.phone ?? '',
          email: last?.email ?? '',
          note: last?.note ?? '',
        ),
      ),
    );
    if (fields == null) return;
    final now = ref.read(clockProvider)().toUtc().toIso8601String();
    final saved = FoundTag.of(fields, luggageId: luggageId, createdAt: tag?.createdAt ?? now);
    store.save(saved);
    if (!context.mounted || (tag != null && foundTagCode(tag) == foundTagCode(saved))) return;
    if (tag != null) {
      showAppSnack(context, 'Print the tag again: the old one still has the old details.');
    } else {
      celebrate(context);
    }
    await _showQr(context, ref, saved);
  }

  Future<void> _showQr(BuildContext context, WidgetRef ref, FoundTag tag) => showAppSheet<void>(
    context,
    (_) => FoundTagQrSheet(code: foundTagCode(tag), bagName: ref.read(luggageProvider(luggageId))?.name ?? ''),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tag = ref.watch(foundTagProvider(luggageId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(
          action: tag == null
              ? null
              : ActionButtons(
                  semanticLabel: 'If found tag options',
                  actions: [
                    AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () => unawaited(_edit(context, ref, tag))),
                    AppAction(
                      label: 'Remove tag',
                      icon: Icons.delete_outline_rounded,
                      onSelect: () => ref.read(foundTagStoreProvider).remove(luggageId),
                      confirm: ActionConfirm(
                        title: 'Remove the tag?',
                        message: 'The app forgets it, but a printed tag still shows your contact details. Throw it away too.',
                        confirmLabel: 'Remove',
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.out,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: KeyedSubtree(
            key: ValueKey(tag != null),
            child: tag != null
                ? _TagCard(tag: tag, onShowQr: () => unawaited(_showQr(context, ref, tag)))
                : _CreatePrompt(onCreate: () => unawaited(_edit(context, ref, null))),
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({this.action});

  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Icon(Icons.qr_code_2_rounded, size: 18, color: c.text3),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(header: true, child: Text('If found tag', style: context.t.section)),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Before the bag has a tag: what one does, and the way to make it.
class _CreatePrompt extends StatelessWidget {
  const _CreatePrompt({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return DashedBox(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        children: [
          const Illustration(Ill.foundTag, height: 130),
          const SizedBox(height: 12),
          Text(
            'Print a QR code with your phone number or email for this bag. Whoever finds it scans it with their camera and can reach you, '
            'without an app or a connection.',
            textAlign: TextAlign.center,
            style: t.small,
          ),
          const SizedBox(height: 16),
          AppButton.secondary(label: 'Create tag', icon: Icons.add_rounded, onPressed: onCreate),
        ],
      ),
    );
  }
}

/// What a finder reads when they scan the tag, and the code to print.
class _TagCard extends StatelessWidget {
  const _TagCard({required this.tag, required this.onShowQr});

  final FoundTag tag;
  final VoidCallback onShowQr;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return AppCard(
      padding: const EdgeInsets.all(16),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tag.label, style: t.headline.copyWith(fontSize: 17)),
          const SizedBox(height: 2),
          Text('What finders see${tag.ownerName.isNotEmpty ? ' · Belongs to ${tag.ownerName}' : ''}', style: t.small),
          if (tag.phone.isNotEmpty) _Contact(icon: Icons.call_outlined, label: 'Phone number', text: tag.phone),
          if (tag.email.isNotEmpty) _Contact(icon: Icons.mail_outline_rounded, label: 'Email address', text: tag.email),
          if (tag.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.accent, width: 3)),
              ),
              child: Text(tag.note, style: t.small.copyWith(color: c.textBody)),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(label: 'Show QR tag', icon: Icons.qr_code_2_rounded, expand: true, onPressed: onShowQr),
        ],
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  const _Contact({required this.icon, required this.label, required this.text});

  final IconData icon;
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Icon(icon, size: 18, color: context.c.text2, semanticLabel: label),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: context.t.small)),
      ],
    ),
  );
}
