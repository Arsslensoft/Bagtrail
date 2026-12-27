import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';
import 'keys.dart';

/// Asks for a PIN, on a number pad with a dot per digit, or for a passcode
/// in a text field. Hands it to [onSubmit] once six digits are in, or on
/// Done for a passcode. [onSubmit] says whether it was taken; when it
/// wasn't, the entry shakes and empties.
class PinEntry extends StatefulWidget {
  const PinEntry({
    super.key,
    required this.kind,
    required this.onSubmit,
    this.enabled = true,
    this.label = 'PIN',
    this.submitLabel = 'Unlock',
  });

  final PinKind kind;
  final Future<bool> Function(String pin) onSubmit;

  /// False while a wait runs: keys and field take nothing.
  final bool enabled;

  /// What screen readers call it.
  final String label;

  /// The passcode's button.
  final String submitLabel;

  @override
  State<PinEntry> createState() => _PinEntryState();
}

class _PinEntryState extends State<PinEntry> with SingleTickerProviderStateMixin {
  final _text = TextEditingController();
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  String _digits = '';
  bool _busy = false;

  bool get _takesInput => widget.enabled && !_busy;

  @override
  void dispose() {
    _text.dispose();
    _shake.dispose();
    super.dispose();
  }

  Future<void> _submit(String pin) async {
    setState(() => _busy = true);
    final taken = await widget.onSubmit(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!taken) {
        _digits = '';
        _text.clear();
      }
    });
    if (!taken) {
      unawaited(HapticFeedback.heavyImpact());
      if (!Motion.reduced(context)) unawaited(_shake.forward(from: 0));
    }
  }

  void _press(String digit) {
    if (!_takesInput || _digits.length >= pinDigits) return;
    HapticFeedback.selectionClick();
    setState(() => _digits += digit);
    if (_digits.length == pinDigits) unawaited(_submit(_digits));
  }

  void _backspace() {
    if (!_takesInput || _digits.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.kind == PinKind.digits ? _buildPad(context) : _buildPasscode(context);
    return AnimatedBuilder(
      animation: _shake,
      // A few damped swings either way, as the phone's own lock screen does.
      builder: (context, child) =>
          Transform.translate(offset: Offset(math.sin(_shake.value * math.pi * 6) * 12 * (1 - _shake.value), 0), child: child),
      child: entry,
    );
  }

  Widget _buildPad(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: widget.label,
          value: '${_digits.length} of $pinDigits digits entered',
          liveRegion: true,
          excludeSemantics: true,
          child: SizedBox(
            height: 24,
            child: _busy
                ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.accent))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < pinDigits; i++)
                        AnimatedContainer(
                          duration: Motion.fast,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _digits.length ? c.accent : Colors.transparent,
                            border: Border.all(color: i < _digits.length ? c.accent : c.lineStrong, width: 1.5),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 32),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['', '0', '<'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            // Three keys with 24 between them, closer together where the screen is too narrow for that.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 3 * (_keySize + 24)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (final key in row)
                    switch (key) {
                      '' => const SizedBox(width: _keySize, height: _keySize),
                      '<' => _Key(
                        label: 'Delete',
                        onTap: _takesInput && _digits.isNotEmpty ? _backspace : null,
                        child: Icon(Icons.backspace_outlined, color: c.text2, size: 24),
                      ),
                      _ => _Key(
                        label: key,
                        onTap: _takesInput ? () => _press(key) : null,
                        filled: true,
                        child: Text(key, style: context.t.mono(size: 26, weight: FontWeight.w500)),
                      ),
                    },
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPasscode(BuildContext context) {
    void submit() {
      if (_takesInput && _text.text.isNotEmpty) unawaited(_submit(_text.text));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _text,
          enabled: _takesInput,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(labelText: widget.label == 'PIN' ? 'Passcode' : widget.label),
        ),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: _text,
          builder: (context, _) => AppButton(
            label: widget.submitLabel,
            large: true,
            expand: true,
            busy: _busy,
            onPressed: widget.enabled && _text.text.isNotEmpty ? submit : null,
          ),
        ),
      ],
    );
  }
}

const _keySize = 72.0;

/// One round key of the number pad.
class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap, required this.child, this.filled = false});

  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        scale: 0.92,
        borderRadius: BorderRadius.circular(_keySize / 2),
        child: AnimatedOpacity(
          duration: Motion.fast,
          opacity: onTap == null && filled ? 0.45 : 1,
          child: Container(
            width: _keySize,
            height: _keySize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? c.surface2 : Colors.transparent,
              border: filled ? Border.all(color: c.line) : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Asks for a new PIN twice, with a way to use a passcode instead. Calls
/// [onChosen] once both match.
class ChoosePin extends StatefulWidget {
  const ChoosePin({super.key, required this.onChosen, this.submitLabel = 'Next'});

  final Future<void> Function(String pin, PinKind kind) onChosen;

  /// The passcode's button on the second step.
  final String submitLabel;

  @override
  State<ChoosePin> createState() => _ChoosePinState();
}

class _ChoosePinState extends State<ChoosePin> {
  PinKind _kind = PinKind.digits;
  String? _first;
  String? _error;

  String get _noun => _kind == PinKind.digits ? 'PIN' : 'passcode';

  Future<bool> _submit(String pin) async {
    final first = _first;
    if (first == null) {
      final problem = pinProblem(pin, _kind);
      if (problem != null) {
        setState(() => _error = problem);
        return false;
      }
      setState(() {
        _first = pin;
        _error = null;
      });
      return true;
    }
    if (pin != first) {
      setState(() {
        _first = null;
        _error = 'The two didn’t match. Choose your $_noun again.';
      });
      return false;
    }
    try {
      await widget.onChosen(pin, _kind);
      return true;
    } catch (err) {
      if (mounted) setState(() => _error = 'The $_noun couldn’t be saved. Try again.');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final confirming = _first != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            confirming ? 'Enter it again' : (_kind == PinKind.digits ? 'Choose a $pinDigits-digit PIN' : 'Choose a passcode'),
            textAlign: TextAlign.center,
            style: t.bodyStrong,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _error ??
              (_kind == PinKind.digits ? 'You’ll need it to open the app.' : 'At least $passcodeMinLength letters, digits or symbols.'),
          textAlign: TextAlign.center,
          style: t.small.copyWith(color: _error == null ? c.text2 : c.danger),
        ),
        const SizedBox(height: 24),
        PinEntry(
          key: ValueKey((_kind, confirming)),
          kind: _kind,
          label: confirming ? 'Confirm $_noun' : 'New $_noun',
          submitLabel: confirming ? widget.submitLabel : 'Next',
          onSubmit: _submit,
        ),
        if (!confirming) ...[
          const SizedBox(height: 8),
          AppButton.quiet(
            label: _kind == PinKind.digits ? 'Use a passcode instead' : 'Use a $pinDigits-digit PIN',
            onPressed: () => setState(() {
              _kind = _kind == PinKind.digits ? PinKind.passcode : PinKind.digits;
              _error = null;
            }),
          ),
        ],
      ],
    );
  }
}
