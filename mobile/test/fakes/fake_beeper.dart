import 'package:bagtrail/utils/beep.dart';
import 'package:flutter_riverpod/misc.dart';

/// A silent [Beeper] that counts its beeps. `FakeScanner.overrides`
/// installs one; on its own: `overrides: [beeper.asOverride]`.
class FakeBeeper implements Beeper {
  int beeps = 0;

  Override get asOverride => beeperProvider.overrideWithValue(this);

  @override
  Future<void> playBeep() async => beeps++;

  @override
  Future<void> dispose() async {}
}
