import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../ui/ui.dart';
import '../trips/reveal.dart';
import 'app_lock.dart';
import 'keys.dart';
import 'lock_config.dart';
import 'lock_screen.dart';
import 'pin_entry.dart';

String _noun(PinKind kind) => kind == PinKind.digits ? 'PIN' : 'passcode';

/// Turning the lock off stopped with files still encrypted.
const _offUnfinishedNote =
    'Turning the lock off didn’t finish: some files couldn’t be decrypted, so it is still on, with its keys. Free up '
    'some space on this phone, then turn it off again.';

/// Turning the lock on stopped with files still plain.
const _onUnfinishedNote =
    'Not every file could be encrypted: some can still be read without the lock. Free up some space on this phone; '
    'the rest is encrypted the next time the app opens with your PIN.';

String _autoLockLabel(Duration after) => after == Duration.zero ? 'At once' : '${after.inMinutes} min';

/// Settings' privacy card: the lock's switch and, while it is on, when it
/// locks itself, erasing after ten wrong PINs, and changing the PIN or the
/// recovery code.
class AppLockSection extends ConsumerWidget {
  const AppLockSection({super.key, this.onErased});

  /// Called once too many wrong PINs, typed here, erased the data.
  final VoidCallback? onErased;

  Future<void> _turnOn(BuildContext context, AppLock lock) async {
    final on = await showAppSheet<bool>(context, (_) => const AppLockSetupSheet());
    if (on != true || !context.mounted) return;
    // Only once it is so: a file left plain is told of in the card instead.
    showAppSnack(
      context,
      lock.onUnfinished ? 'The lock is on, but not every file is encrypted yet.' : 'The lock is on. Everything on this phone is encrypted.',
    );
  }

  Future<void> _check(BuildContext context, _Check check) async {
    final done = await showAppSheet<_CheckEnd>(context, (_) => _PinCheckSheet(check: check));
    if (!context.mounted) return;
    switch (done) {
      case _CheckEnd.erased:
        onErased?.call();
      case _CheckEnd.done:
        showAppSnack(context, switch (check) {
          _Check.turnOff => 'The lock is off. Nothing on this phone is encrypted now.',
          _Check.changePin => 'The new PIN is set.',
          _Check.newRecovery => 'The new recovery code is set. The old one no longer works.',
        });
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) {
        final c = context.c;
        final t = context.t;
        final on = lock.enabled;
        final noun = _noun(lock.kind);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchRow(
              icon: Icons.lock_rounded,
              title: 'Lock with a PIN',
              subtitle: !on
                  ? 'Off'
                  : lock.onUnfinished
                  ? 'On: some files aren’t encrypted yet'
                  : 'On: everything on this phone is encrypted',
              value: on,
              onChanged: (value) => value ? _turnOn(context, lock) : _check(context, _Check.turnOff),
            ),
            const SizedBox(height: 6),
            Text(
              on
                  ? 'The app opens only with your $noun or recovery code. A copy of its files, or a backup, can’t be read '
                        'without them, even with the $noun, on another phone.'
                  : 'The app then opens only with your PIN, and your trips, bags, photos and records are encrypted on this '
                        'phone, so its files and backups can’t be read without it.',
              style: t.caption.copyWith(color: c.text2),
            ),
            if (lock.offUnfinished) ...[const SizedBox(height: 12), const Notice(message: _offUnfinishedNote, tone: NoticeTone.warning)],
            if (lock.onUnfinished) ...[const SizedBox(height: 12), const Notice(message: _onUnfinishedNote, tone: NoticeTone.warning)],
            if (on && defaultTargetPlatform == TargetPlatform.android) ...[
              const SizedBox(height: 6),
              Text('While it is on, screenshots of the app are blocked.', style: t.caption.copyWith(color: c.text2)),
            ],
            Reveal(
              alignment: Alignment.topLeft,
              child: !on
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 20),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ExcludeSemantics(
                            child: Text('Lock after leaving the app', style: t.smallStrong.copyWith(color: c.textBody)),
                          ),
                        ),
                        SegmentedControl<Duration>(
                          semanticLabel: 'Lock after leaving the app',
                          value: lock.autoLock,
                          onChanged: lock.setAutoLock,
                          options: [for (final after in autoLockChoices) SegmentOption(after, _autoLockLabel(after))],
                        ),
                        const SizedBox(height: 12),
                        SwitchRow(
                          icon: Icons.delete_sweep_rounded,
                          title: 'Erase after $eraseAfterAttempts wrong ${noun}s',
                          subtitle: 'Everything on this phone, in a row',
                          value: lock.eraseAfterFailures,
                          onChanged: lock.setEraseAfterFailures,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AppButton.secondary(label: 'Lock now', icon: Icons.lock_clock_rounded, onPressed: lock.lockNow),
                            AppButton.secondary(
                              label: 'Change $noun',
                              icon: Icons.password_rounded,
                              onPressed: () => _check(context, _Check.changePin),
                            ),
                            AppButton.secondary(
                              label: 'New recovery code',
                              icon: Icons.key_rounded,
                              onPressed: () => _check(context, _Check.newRecovery),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// The recovery code, large, to write down or keep in a password manager,
/// with a box to tick once it is saved.
class RecoveryCodeCard extends StatelessWidget {
  const RecoveryCodeCard({super.key, required this.code, required this.saved, required this.onSaved});

  final String code;
  final bool saved;
  final ValueChanged<bool> onSaved;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.line),
          ),
          child: Semantics(
            label: 'Recovery code, ${code.split('').join(' ')}',
            excludeSemantics: true,
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [for (final group in code.split('-')) Text(group, style: t.mono(size: 22, weight: FontWeight.w600))],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton.quiet(
            label: 'Copy',
            icon: Icons.copy_rounded,
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: code)));
              showAppSnack(context, 'Copied. Paste it into your password manager, then copy something else.');
            },
          ),
        ),
        const SizedBox(height: 6),
        CheckboxListTile(
          value: saved,
          onChanged: (value) => onSaved(value ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('I’ve saved my recovery code', style: t.bodyStrong),
          subtitle: Text('Without it, a forgotten PIN or a new phone means the data is gone.', style: t.caption),
        ),
      ],
    );
  }
}

enum _SetupStep { choose, recovery, encrypting }

/// Turns the lock on: a PIN chosen twice, the recovery code to save, then
/// everything encrypted, with its progress. Pops with true once done.
class AppLockSetupSheet extends ConsumerStatefulWidget {
  const AppLockSetupSheet({super.key});

  @override
  ConsumerState<AppLockSetupSheet> createState() => _AppLockSetupSheetState();
}

class _AppLockSetupSheetState extends ConsumerState<AppLockSetupSheet> {
  _SetupStep _step = _SetupStep.choose;
  String? _pin;
  PinKind _kind = PinKind.digits;
  final Uint8List _secret = newRecoverySecret();
  bool _saved = false;
  String? _error;

  Future<void> _chosen(String pin, PinKind kind) async => setState(() {
    _pin = pin;
    _kind = kind;
    _step = _SetupStep.recovery;
  });

  Future<void> _turnOn() async {
    setState(() {
      _step = _SetupStep.encrypting;
      _error = null;
    });
    try {
      await ref.read(appLockProvider).enable(_pin!, _kind, recoverySecret: _secret);
      unawaited(HapticFeedback.mediumImpact());
      if (mounted) Navigator.of(context).pop(true);
    } catch (err) {
      debugPrint('Could not turn the lock on: $err');
      if (!mounted) return;
      // The lock file is written first, so the rest is encrypted at the next unlock.
      final lock = ref.read(appLockProvider);
      final files = switch (err) {
        StillPlainError(count: 1) => 'One file',
        StillPlainError(:final count) => '$count files',
        _ => 'Not every file',
      };
      setState(() {
        _step = lock.enabled ? _SetupStep.encrypting : _SetupStep.recovery;
        _error = lock.enabled
            ? '$files couldn’t be encrypted yet, and can still be read without the lock, as when this phone is short of '
                  'space. The lock is on, and the rest is encrypted the next time the app opens with your PIN.'
            : 'The lock couldn’t be turned on. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final encrypting = _step == _SetupStep.encrypting;
    return PopScope(
      canPop: !encrypting || _error != null,
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) => AppSheet(
          title: 'Lock with a PIN',
          subtitle: switch (_step) {
            _SetupStep.choose => 'Step 1 of 3',
            _SetupStep.recovery => 'Step 2 of 3: your recovery code',
            _SetupStep.encrypting => 'Step 3 of 3: encrypting',
          },
          icon: Icons.lock_rounded,
          onClose: encrypting && _error == null ? () {} : null,
          actions: [
            if (_step == _SetupStep.recovery) AppButton(label: 'Turn on the lock', large: true, onPressed: _saved ? _turnOn : null),
            if (encrypting && _error != null)
              AppButton.secondary(label: 'Done', large: true, onPressed: () => Navigator.of(context).pop(true)),
          ],
          children: switch (_step) {
            _SetupStep.choose => [ChoosePin(onChosen: _chosen)],
            _SetupStep.recovery => [
              Text(
                'If you forget your ${_noun(_kind)}, or restore a backup to a new phone, this code is the only way in. Write it '
                'down or keep it in a password manager, away from this phone.',
                style: context.t.body.copyWith(color: context.c.textBody),
              ),
              const SizedBox(height: 18),
              RecoveryCodeCard(code: formatRecoveryCode(_secret), saved: _saved, onSaved: (saved) => setState(() => _saved = saved)),
              if (_error != null) ...[const SizedBox(height: 12), Notice(message: _error!, tone: NoticeTone.error)],
            ],
            _SetupStep.encrypting => [
              Text(
                'Your trips, bags, photos and records are being encrypted. Keep the app open until it is done.',
                style: context.t.body.copyWith(color: context.c.textBody),
              ),
              const SizedBox(height: 20),
              ProgressBar(
                value: lock.progress ?? 0,
                semanticLabel: 'Encrypting',
                semanticValue: '${((lock.progress ?? 0) * 100).round()}%',
              ),
              if (_error != null) ...[const SizedBox(height: 16), Notice(message: _error!, tone: NoticeTone.warning)],
            ],
          },
        ),
      ),
    );
  }
}

/// What the PIN is asked for in settings.
enum _Check { turnOff, changePin, newRecovery }

enum _CheckEnd { done, erased }

/// Asks for the PIN, then turns the lock off, or lets a new PIN be chosen,
/// or shows a new recovery code. Wrong PINs count as on the lock screen.
class _PinCheckSheet extends ConsumerStatefulWidget {
  const _PinCheckSheet({required this.check});

  final _Check check;

  @override
  ConsumerState<_PinCheckSheet> createState() => _PinCheckSheetState();
}

class _PinCheckSheetState extends ConsumerState<_PinCheckSheet> {
  bool _checked = false;
  bool _busy = false;
  String? _note;
  Timer? _tick;
  final Uint8List _secret = newRecoverySecret();
  bool _saved = false;

  AppLock get _lock => ref.read(appLockProvider);

  @override
  void initState() {
    super.initState();
    _watchWait();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _watchWait() {
    _tick?.cancel();
    if (_lock.waitLeft == Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() {});
      if (_lock.waitLeft == Duration.zero) timer.cancel();
    });
  }

  Future<bool> _submit(String pin) async {
    final UnlockResult result;
    try {
      if (widget.check == _Check.turnOff) setState(() => _busy = true);
      result = widget.check == _Check.turnOff ? await _lock.disable(pin) : await _lock.checkPin(pin);
    } on StillEncryptedError {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'Not every file could be decrypted, so the lock stays on. Free up space and try again.';
        });
      }
      return false;
    } catch (err) {
      debugPrint('Could not check the PIN: $err');
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'Something went wrong. Try again.';
        });
      }
      return false;
    }
    if (!mounted) return result.ok;
    setState(() => _busy = false);
    switch (result.outcome) {
      case UnlockOutcome.unlocked:
        if (widget.check == _Check.turnOff) {
          Navigator.of(context).pop(_CheckEnd.done);
        } else {
          setState(() {
            _checked = true;
            _note = null;
          });
        }
        return true;
      case UnlockOutcome.erased:
        Navigator.of(context).pop(_CheckEnd.erased);
        return true;
      case UnlockOutcome.wrong:
        setState(() => _note = 'Wrong ${_noun(_lock.kind)}. ${attemptsNote(_lock)}');
        _watchWait();
        return false;
      case UnlockOutcome.waiting:
        _watchWait();
        return false;
      case UnlockOutcome.noDeviceKey:
        setState(() => _note = 'This phone has lost the key that goes with your PIN. Lock the app and open it with your recovery code.');
        return false;
    }
  }

  Future<void> _newPin(String pin, PinKind kind) async {
    await _lock.setPin(pin, kind);
    if (mounted) Navigator.of(context).pop(_CheckEnd.done);
  }

  Future<void> _replaceRecovery() async {
    setState(() => _busy = true);
    try {
      await _lock.replaceRecovery(_secret);
      if (mounted) Navigator.of(context).pop(_CheckEnd.done);
    } catch (err) {
      debugPrint('Could not replace the recovery code: $err');
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'The new code couldn’t be saved. Your old code still works.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final c = context.c;
    final t = context.t;
    final noun = _noun(lock.kind);
    final wait = lock.waitLeft;
    // Once the PIN is right, while the files are decrypted.
    final decrypting = widget.check == _Check.turnOff && _busy && lock.progress != null;
    final (title, icon) = switch (widget.check) {
      _Check.turnOff => ('Turn off the lock', Icons.lock_open_rounded),
      _Check.changePin => ('Change $noun', Icons.password_rounded),
      _Check.newRecovery => ('New recovery code', Icons.key_rounded),
    };
    return PopScope(
      canPop: !decrypting,
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) => AppSheet(
          title: title,
          icon: icon,
          onClose: decrypting ? () {} : null,
          actions: [
            if (_checked && widget.check == _Check.newRecovery)
              AppButton(label: 'Use the new code', large: true, busy: _busy, onPressed: _saved ? _replaceRecovery : null),
          ],
          children: [
            if (decrypting) ...[
              Text('Everything is being decrypted. Keep the app open until it is done.', style: t.body.copyWith(color: c.textBody)),
              const SizedBox(height: 20),
              ProgressBar(value: lock.progress ?? 0, semanticLabel: 'Decrypting'),
            ] else if (!_checked) ...[
              Text(switch (widget.check) {
                _Check.turnOff => 'Enter your $noun. Everything on this phone is decrypted, and the app opens without it.',
                _Check.changePin => 'Enter your current $noun.',
                _Check.newRecovery => 'Enter your $noun. The old recovery code stops working once the new one is set.',
              }, style: t.body.copyWith(color: c.textBody)),
              const SizedBox(height: 12),
              SizedBox(
                height: 44,
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    wait > Duration.zero ? 'Too many wrong ${noun}s. Try again in ${formatWait(wait)}.' : (_note ?? ''),
                    style: t.small.copyWith(color: c.danger),
                  ),
                ),
              ),
              Center(
                child: PinEntry(
                  kind: lock.kind,
                  enabled: wait == Duration.zero,
                  label: noun == 'PIN' ? 'PIN' : 'Passcode',
                  submitLabel: widget.check == _Check.turnOff ? 'Turn off' : 'Next',
                  onSubmit: _submit,
                ),
              ),
            ] else if (widget.check == _Check.changePin)
              Center(
                child: ChoosePin(submitLabel: 'Save', onChosen: _newPin),
              )
            else ...[
              Text(
                'Write the new code down or keep it in a password manager. The old one stops working.',
                style: t.body.copyWith(color: c.textBody),
              ),
              const SizedBox(height: 18),
              RecoveryCodeCard(code: formatRecoveryCode(_secret), saved: _saved, onSaved: (saved) => setState(() => _saved = saved)),
              if (_note != null) ...[const SizedBox(height: 12), Notice(message: _note!, tone: NoticeTone.error)],
            ],
          ],
        ),
      ),
    );
  }
}
