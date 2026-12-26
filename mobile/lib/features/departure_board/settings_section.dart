import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';
import '../trips/reveal.dart';
import 'live_activity.dart';
import 'settings.dart';
import 'trip_reminders.dart';

/// The travel times offered for the time-to-leave reminder, in minutes.
const travelChoices = [15, 30, 45, 60, 90, 120];

/// The departure board in settings: where its widget is added, the flight
/// on the lock screen, and the trip reminders.
class DepartureBoardSection extends ConsumerWidget {
  const DepartureBoardSection({super.key});

  /// Turns a reminder on once the phone allows notifications, or says why not.
  Future<void> _turnOn(BuildContext context, WidgetRef ref, void Function() save) async {
    if (await ref.read(tripRemindersProvider).requestPermission()) {
      save();
    } else if (context.mounted) {
      showAppSnack(context, 'Allow notifications for Bagtrail in your phone’s settings first.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final settings = ref.watch(boardSettingsProvider);
    final store = ref.read(boardSettingsStoreProvider);
    final ios = ref.watch(isIOSProvider);
    // Android shows its countdown in a notification, which every phone can.
    final lockScreen = !ios || (ref.watch(liveActivityAvailableProvider).value ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Add the Departure board widget from your home screen to see your next flight count down. '
          'Type the gate and any delay in on the trip and it follows.',
          style: t.small.copyWith(color: c.text2),
        ),
        const SizedBox(height: 8),
        if (lockScreen)
          SwitchRow(
            title: 'Flight on the lock screen',
            subtitle: ios
                ? '6 hours before departure, until you land. Off while the app lock is on.'
                : 'A countdown in your notifications from 6 hours before departure. Off while the app lock is on.',
            icon: Icons.phone_iphone_rounded,
            value: settings.liveActivityOn,
            onChanged: (on) => store.updateSettings(liveActivity: on),
          ),
        SwitchRow(
          title: 'Time to leave',
          subtitle: 'When to set off: ${settings.travelTime.inMinutes} min to the airport, then 3 hours there.',
          icon: Icons.directions_car_rounded,
          value: settings.timeToLeaveOn,
          onChanged: (on) => on
              ? unawaited(_turnOn(context, ref, () => store.updateSettings(timeToLeave: true)))
              : store.updateSettings(timeToLeave: false),
        ),
        Reveal(
          child: settings.timeToLeaveOn
              ? Padding(
                  padding: const EdgeInsets.only(left: 52, bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final minutes in travelChoices)
                        ToggleChip(
                          selected: settings.travelTime.inMinutes == minutes,
                          label: minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${minutes % 60}'}',
                          semanticLabel: '$minutes minutes to the airport',
                          onTap: () => store.updateSettings(travelMinutes: minutes),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        SwitchRow(
          title: 'Customs reminder',
          subtitle: 'A day before you fly, while the customs check has things left to do.',
          icon: Icons.fact_check_rounded,
          value: settings.customsNudgeOn,
          onChanged: (on) => on
              ? unawaited(_turnOn(context, ref, () => store.updateSettings(customsNudge: true)))
              : store.updateSettings(customsNudge: false),
        ),
      ],
    );
  }
}
