import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../app_lock/app_lock.dart';
import 'board.dart';
import 'live_activity.dart';
import 'settings.dart';

/// "Show on lock screen" on the trip page, on an iPhone that can show Live
/// Activities: from a day before the flight until it lands, unless the app
/// lock is on or the setting is off. The app starts one on its own only
/// [liveActivityLead] before departure.
class LockScreenButton extends ConsumerWidget {
  const LockScreenButton({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(liveActivityAvailableProvider).value ?? false;
    final state = boardState(trip, ref.watch(clockProvider)());
    if (!available ||
        !ref.watch(boardSettingsProvider).liveActivityOn ||
        ref.watch(appLockProvider).enabled ||
        !(state == BoardState.today || state == BoardState.boarding || state == BoardState.inFlight)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: AppButton.quiet(
        label: 'Show on lock screen',
        icon: Icons.phone_iphone_rounded,
        onPressed: () {
          final now = ref.read(clockProvider)();
          final snapshot = boardSnapshot([trip], now, luggages: ref.read(tripLuggagesProvider(trip.id)));
          if (snapshot == null) return;
          unawaited(ref.read(flightActivityControllerProvider).show(snapshot));
          showAppSnack(context, 'Your flight is on the lock screen.');
        },
      ),
    );
  }
}
