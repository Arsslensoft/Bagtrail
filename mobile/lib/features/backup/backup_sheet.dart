import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../ui/ui.dart';
import '../../utils/pick_media.dart';
import '../../utils/share_file.dart';
import 'backup_file.dart';
import 'replica.dart';

/// Seals this phone's trips into a backup file and hands it to the share
/// sheet, to save anywhere.
Future<void> saveBackupFile(BuildContext context) => showAppSheet<void>(context, (_) => const BackupSheet(restoring: false));

/// Picks a backup file and merges its trips into this phone's.
Future<void> restoreBackupFile(BuildContext context, WidgetRef ref) async {
  final picked = await ref.read(mediaPickerProvider).pickFile(extensions: const ['json']);
  if (picked == null || !context.mounted) return;
  await showAppSheet<void>(context, (_) => BackupSheet(restoring: true, file: utf8.decode(picked.bytes, allowMalformed: true)));
}

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// Asks for the passphrase, then saves or restores.
class BackupSheet extends ConsumerStatefulWidget {
  const BackupSheet({super.key, required this.restoring, this.file});

  final bool restoring;

  /// The picked file's text, when restoring.
  final String? file;

  @override
  ConsumerState<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends ConsumerState<BackupSheet> {
  final _passphrase = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _done;

  @override
  void dispose() {
    _passphrase.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final passphrase = _passphrase.text;
    if (!widget.restoring) {
      if (passphrase.length < minPassphraseLength) {
        setState(() => _error = 'Use at least $minPassphraseLength characters.');
        return;
      }
      if (passphrase != _again.text) {
        setState(() => _error = 'The two passphrases aren’t the same.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final origin = shareOrigin(context);
    final clock = ref.read(clockProvider);
    final now = clock();
    // Read afresh each time, as deleting the data clears what it keeps.
    final replica = Replica(ref.read(recordStoreProvider), wall: clock);
    // Each await below may outlast the sheet, closed meanwhile: what is
    // left then isn't done, as no one is there to see it.
    try {
      if (widget.restoring) {
        final records = await openBackup(widget.file!, passphrase);
        if (!mounted) return;
        final result = restoreBackup(replica, records);
        unawaited(HapticFeedback.mediumImpact());
        setState(
          () => _done = result.changed == 0
              ? 'Nothing new: this phone already has everything in the backup.'
              : 'Restored ${_count(result.trips, 'trip')}, ${_count(result.bags, 'bag')} and ${_count(result.items, 'item')}. '
                    'Anything newer on this phone was kept.',
        );
      } else {
        final text = await sealBackup(replica.records(), passphrase, now: now);
        if (!mounted) return;
        await ref
            .read(fileSharerProvider)
            .saveJsonFile(
              'bagtrail-backup-${isoDate(now)}.json',
              text,
              const ShareCopy(title: 'Bagtrail backup', text: 'A Bagtrail backup of my trips, sealed with a passphrase.'),
              origin: origin,
            );
        if (!mounted) return;
        setState(() => _done = 'Saved. Keep the passphrase somewhere safe: without it, the file can’t be opened.');
      }
    } on BackupException catch (err) {
      if (mounted) setState(() => _error = err.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = widget.restoring ? 'The backup couldn’t be restored. Try again.' : 'The backup couldn’t be made. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final restoring = widget.restoring;
    final done = _done;
    return AppSheet(
      title: restoring ? 'Restore a backup' : 'Save a backup',
      icon: restoring ? Icons.settings_backup_restore_rounded : Icons.save_alt_rounded,
      actions: [
        if (done != null)
          AppButton(label: 'Done', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop())
        else ...[
          AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: _busy ? null : () => Navigator.of(context).maybePop()),
          AppButton(label: restoring ? 'Restore' : 'Save', large: true, expand: true, busy: _busy, onPressed: _busy ? null : _run),
        ],
      ],
      children: [
        if (done != null)
          Semantics(
            liveRegion: true,
            child: Notice(message: done, tone: NoticeTone.success),
          )
        else ...[
          Text(
            restoring
                ? 'Your trips, bags and items from the backup join those on this phone. Where both have changed something, '
                      'the newer change stays.'
                : 'Your trips, with their packing lists, bags and items, in one file sealed with a passphrase. Save it anywhere, '
                      'and restore it on any phone, iPhone or Android. Photos, claim packs and tag guard records stay on this phone.',
            style: t.body.copyWith(color: c.textBody),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passphrase,
            obscureText: true,
            autofocus: true,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Passphrase'),
          ),
          if (!restoring) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _again,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'The passphrase again'),
            ),
            const SizedBox(height: 8),
            Text('It isn’t kept anywhere. Without it, the file can’t be opened.', style: t.caption.copyWith(color: c.text3)),
          ],
          if (_error != null) ...[const SizedBox(height: 12), Notice(message: _error!, tone: NoticeTone.error)],
        ],
      ],
    );
  }
}
