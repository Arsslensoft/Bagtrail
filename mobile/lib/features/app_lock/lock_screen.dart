import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';
import 'app_lock.dart';
import 'keys.dart';
import 'pin_entry.dart';

/// "0:28", or "14:05", or "1:00:00".
String formatWait(Duration wait) {
  final seconds = wait.inSeconds + (wait.inMilliseconds % 1000 > 0 ? 1 : 0);
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

String _tries(int n) => '$n ${n == 1 ? 'try' : 'tries'}';

/// What the lock screen says after a wrong PIN: how many tries are left
/// before a wait, or before the data is erased.
String attemptsNote(AppLock lock) {
  final left = lock.attemptsLeft;
  if (lock.eraseAfterFailures && lock.failureCount + left >= eraseAfterAttempts) {
    return left == 1 ? 'One more wrong PIN erases everything on this phone.' : '${_tries(left)} left before everything is erased.';
  }
  return lock.failureCount < freeAttempts ? '${_tries(left)} left before a wait.' : 'Wrong again, and the wait gets longer.';
}

enum _Mode { pin, recovery }

/// The lock screen: the PIN pad, or the recovery code, or, when the lock's
/// settings are damaged, a way to erase everything and start again. While a
/// switch between plain and encrypted files finishes, its progress.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.lock, this.onErased});

  final AppLock lock;

  /// Called after everything was erased from here.
  final VoidCallback? onErased;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  _Mode _mode = _Mode.pin;
  String? _note;
  bool _noteIsError = false;
  Timer? _tick;
  final _code = TextEditingController();
  bool _checkingCode = false;
  String? _codeError;

  AppLock get _lock => widget.lock;

  @override
  void initState() {
    super.initState();
    _watchWait();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    super.dispose();
  }

  /// Counts the wait down, a second at a time, while one runs.
  void _watchWait() {
    _tick?.cancel();
    if (_lock.waitLeft == Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() {});
      if (_lock.waitLeft == Duration.zero) {
        timer.cancel();
        // What the next wrong PIN costs, which may be everything.
        setState(() => _note = _lock.failureCount > 0 ? attemptsNote(_lock) : null);
      }
    });
  }

  Future<bool> _unlock(String pin) async {
    final UnlockResult result;
    try {
      result = await _lock.unlock(pin);
    } catch (err) {
      if (mounted) _say('The app couldn’t be opened. Try again.', error: true);
      return false;
    }
    if (!mounted) return result.ok;
    switch (result.outcome) {
      case UnlockOutcome.unlocked:
        unawaited(HapticFeedback.mediumImpact());
        _say(null);
        return true;
      case UnlockOutcome.erased:
        widget.onErased?.call();
        return true;
      case UnlockOutcome.wrong:
        _say('Wrong ${_lock.kind == PinKind.digits ? 'PIN' : 'passcode'}. ${attemptsNote(_lock)}', error: true);
        _watchWait();
        return false;
      case UnlockOutcome.waiting:
        _watchWait();
        return false;
      case UnlockOutcome.noDeviceKey:
        setState(() => _mode = _Mode.recovery);
        return false;
    }
  }

  void _say(String? note, {bool error = false}) => setState(() {
    _note = note;
    _noteIsError = error;
  });

  Future<void> _useCode() async {
    setState(() {
      _checkingCode = true;
      _codeError = null;
    });
    var opened = false;
    String? error;
    try {
      opened = await _lock.unlockWithRecovery(_code.text);
      if (!opened) error = 'That code doesn’t open this app. Check each group of letters and digits.';
    } catch (_) {
      error = 'The app couldn’t be opened. Try again.';
    }
    if (!mounted) return;
    setState(() {
      _checkingCode = false;
      _codeError = error;
    });
    if (opened) {
      _code.clear();
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  Future<void> _erase() async {
    final confirmed = await showConfirmSheet(
      context,
      title: 'Erase everything?',
      message:
          'Every trip and bag on this phone is deleted, with their items, photos, packing lists, claim packs and tag guard '
          'records, and the lock is turned off. Printed “if found” tags still show the details on them. This can’t be undone.',
      confirmLabel: 'Erase',
      icon: Icons.delete_forever_rounded,
    );
    if (!confirmed) return;
    try {
      await _lock.erase();
      widget.onErased?.call();
    } catch (_) {
      if (mounted) _say('Not everything could be erased. Try again.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lock,
    builder: (context, _) {
      final c = context.c;
      final padding = MediaQuery.paddingOf(context);
      return Scaffold(
        backgroundColor: c.bg,
        body: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, padding.top + 32, 24, padding.bottom + 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AnimatedSwitcher(
                duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
                child: KeyedSubtree(key: ValueKey(_view), child: _buildView(context)),
              ),
            ),
          ),
        ),
      );
    },
  );

  String get _view {
    if (_lock.damaged) return 'damaged';
    if (_lock.progress != null) return 'progress';
    if (_lock.mustChoosePin) return 'choose';
    if (_mode == _Mode.recovery || !_lock.canUsePin) return 'recovery';
    return 'pin';
  }

  Widget _buildView(BuildContext context) => switch (_view) {
    'damaged' => _buildDamaged(context),
    'progress' => _buildProgress(context),
    'choose' => _buildChoose(context),
    'recovery' => _buildRecovery(context),
    _ => _buildPin(context),
  };

  Widget _heading(BuildContext context, {required IconData icon, required String title, String? message, Color? color}) {
    final t = context.t;
    return Column(
      children: [
        IconTile(icon: icon, size: 60, color: color),
        const SizedBox(height: 18),
        Semantics(
          header: true,
          child: Text(title, textAlign: TextAlign.center, style: t.headline),
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: t.small.copyWith(color: context.c.textBody),
          ),
        ],
      ],
    );
  }

  Widget _buildPin(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final wait = _lock.waitLeft;
    final noun = _lock.kind == PinKind.digits ? 'PIN' : 'passcode';
    final note = wait > Duration.zero ? 'Too many wrong ${noun}s. Try again in ${formatWait(wait)}.' : _note;
    return Column(
      children: [
        _heading(context, icon: Icons.lock_rounded, title: 'Enter your $noun', message: 'Bagtrail is locked.'),
        const SizedBox(height: 14),
        SizedBox(
          height: 44,
          child: Semantics(
            liveRegion: true,
            child: Text(
              note ?? '',
              textAlign: TextAlign.center,
              style: t.small.copyWith(color: _noteIsError || wait > Duration.zero ? c.danger : c.text2),
            ),
          ),
        ),
        const SizedBox(height: 10),
        PinEntry(kind: _lock.kind, enabled: wait == Duration.zero, label: noun == 'PIN' ? 'PIN' : 'Passcode', onSubmit: _unlock),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            if (_lock.hasRecoveryCode) AppButton.quiet(label: 'Use recovery code', onPressed: () => setState(() => _mode = _Mode.recovery)),
            AppButton.quiet(label: 'Forgot it?', onPressed: _erase),
          ],
        ),
      ],
    );
  }

  Widget _buildRecovery(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          context,
          icon: Icons.key_rounded,
          title: 'Enter your recovery code',
          message: 'The $recoveryCodeLength letters and digits you saved when you turned the lock on.',
        ),
        if (!_lock.canUsePin) ...[
          const SizedBox(height: 18),
          const Notice(
            message:
                'This phone doesn’t have the key that goes with your PIN, as happens when a backup is restored to a new '
                'phone. Your recovery code opens the app, then you choose a new PIN.',
            tone: NoticeTone.info,
          ),
        ],
        const SizedBox(height: 22),
        TextField(
          controller: _code,
          enabled: !_checkingCode && _lock.hasRecoveryCode,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          style: t.mono(size: 17),
          decoration: InputDecoration(labelText: 'Recovery code', hintText: 'XXXX-XXXX-…', errorText: _codeError),
          onSubmitted: (_) => _useCode(),
        ),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: _code,
          builder: (context, _) => AppButton(
            label: 'Open',
            large: true,
            expand: true,
            busy: _checkingCode,
            onPressed: _code.text.trim().isEmpty ? null : _useCode,
          ),
        ),
        if (!_lock.hasRecoveryCode) ...[
          const SizedBox(height: 12),
          Text(
            'There is no recovery code for this lock.',
            textAlign: TextAlign.center,
            style: t.small.copyWith(color: c.danger),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            if (_lock.canUsePin)
              AppButton.quiet(
                label: 'Use the ${_lock.kind == PinKind.digits ? 'PIN' : 'passcode'}',
                onPressed: () => setState(() {
                  _mode = _Mode.pin;
                  _codeError = null;
                }),
              ),
            AppButton.quiet(label: 'Lost it? Erase everything', onPressed: _erase),
          ],
        ),
      ],
    );
  }

  Widget _buildChoose(BuildContext context) => Column(
    children: [
      _heading(
        context,
        icon: Icons.lock_reset_rounded,
        title: 'Choose a new PIN',
        message: 'The recovery code opened the app. From now on, the new PIN opens it.',
      ),
      const SizedBox(height: 28),
      ChoosePin(submitLabel: 'Save', onChosen: _lock.setPin),
    ],
  );

  Widget _buildProgress(BuildContext context) {
    final progress = _lock.progress ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          context,
          icon: Icons.enhanced_encryption_rounded,
          title: 'Finishing up',
          message: 'The last switch between plain and encrypted files was cut off. Keep the app open while it finishes.',
        ),
        const SizedBox(height: 24),
        ProgressBar(value: progress, semanticLabel: 'Finishing up', semanticValue: '${(progress * 100).round()}%'),
      ],
    );
  }

  Widget _buildDamaged(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        context,
        icon: Icons.lock_rounded,
        color: context.c.danger,
        title: 'The lock can’t be opened',
        message:
            'Its settings on this phone are damaged or missing, so the data can’t be decrypted, with the PIN or the '
            'recovery code. Erase everything to start again.',
      ),
      if (_note != null) ...[const SizedBox(height: 16), Notice(message: _note!, tone: NoticeTone.error)],
      const SizedBox(height: 24),
      AppButton.danger(label: 'Erase everything', large: true, expand: true, onPressed: _erase),
    ],
  );
}
