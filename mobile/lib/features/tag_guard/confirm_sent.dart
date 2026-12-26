import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';
import '../../utils/share_file.dart';
import 'send.dart';
import 'settings.dart';
import 'store.dart';

/// Hands a record to the share sheet with [send], then asks what the app
/// can't see: whether it went, when the phone didn't say, and whether it
/// went to [contact], who the statement card then names. Returns a note for
/// the traveller when the record isn't marked as sent and they should know
/// why, or null. Throws what [send] throws.
Future<String?> sendAndAsk(BuildContext context, WidgetRef ref, Future<SendOutcome> Function() send, {TrustedContact? contact}) async {
  // Read now: the sheet may outlive the screen that opened it.
  final store = ref.read(guardStoreProvider);
  final outcome = await send();
  final tripId = outcome.record.tripId;
  final name = contact?.name;
  switch (outcome.result) {
    case ShareResult.cancelled:
      return null;
    case ShareResult.shared:
      unawaited(HapticFeedback.mediumImpact());
      if (name == null || currentSeal(outcome.record)?.sentTo == name || !context.mounted) return null;
      final theirs = await showConfirmSheet(
        context,
        title: 'Did it go to $name?',
        message: 'The app can’t see who you sent it to. If it went to $name, your statement card will say they have a copy.',
        confirmLabel: 'Yes',
        cancelLabel: 'No, someone else',
        destructive: false,
        icon: Icons.send_rounded,
      );
      if (theirs) store.noteSentTo(tripId, name);
      return null;
    case ShareResult.unknown:
      const unsent = "The phone didn't say whether the file went out, so it isn't marked as sent.";
      if (currentSeal(outcome.record) == null || !context.mounted) return unsent;
      final sent = await showConfirmSheet(
        context,
        title: name == null ? 'Did you send it?' : 'Did you send it to $name?',
        message: 'The phone didn’t say whether the file went out. Say so once it has: the record then shows it was sent.',
        confirmLabel: 'Yes, I sent it',
        cancelLabel: 'Not yet',
        destructive: false,
        icon: Icons.send_rounded,
      );
      if (!sent) return unsent;
      try {
        store.markShared(tripId, 'share-sheet', to: name);
        return null;
      } on GuardRecordError {
        // Opened meanwhile, to make changes: the new version is sent on its own.
        return unsent;
      }
  }
}
