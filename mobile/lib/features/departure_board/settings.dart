/// The departure board's settings, in the `departure_board_settings` record.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';

const _unset = Object();

/// How long the traveller takes to reach the airport, until they say.
const defaultTravelMinutes = 45;

class BoardSettings {
  const BoardSettings({this.liveActivity, this.timeToLeave, this.travelMinutes, this.customsNudge});

  static BoardSettings fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    final minutes = asNum(map['travelMinutes']);
    return BoardSettings(
      liveActivity: asBool(map['liveActivity']),
      timeToLeave: asBool(map['timeToLeave']),
      travelMinutes: minutes != null && minutes > 0 ? minutes.round() : null,
      customsNudge: asBool(map['customsNudge']),
    );
  }

  /// Puts the next flight on the lock screen: a Live Activity on iOS, an
  /// ongoing notification on Android. Unset means on.
  final bool? liveActivity;

  /// Reminds the traveller when to leave for the airport. Off until they
  /// turn it on, since a wrong time is worse than none.
  final bool? timeToLeave;

  /// How long the journey to the airport takes, in minutes.
  final int? travelMinutes;

  /// Reminds the traveller a day before departure when the customs check
  /// has things left to do. Off until they turn it on.
  final bool? customsNudge;

  bool get liveActivityOn => liveActivity ?? true;
  bool get timeToLeaveOn => timeToLeave ?? false;
  bool get customsNudgeOn => customsNudge ?? false;
  Duration get travelTime => Duration(minutes: travelMinutes ?? defaultTravelMinutes);

  JsonMap toJson() =>
      compactJson({'liveActivity': liveActivity, 'timeToLeave': timeToLeave, 'travelMinutes': travelMinutes, 'customsNudge': customsNudge});
}

/// Reads and changes the settings.
class BoardSettingsStore {
  BoardSettingsStore(this._store);

  final RecordStore _store;

  BoardSettings getSettings() => BoardSettings.fromJson(_store.readJson(StorageKeys.departureBoardSettings));

  /// Changes the settings given; one given as null is cleared, one left out stays.
  BoardSettings updateSettings({
    Object? liveActivity = _unset,
    Object? timeToLeave = _unset,
    Object? travelMinutes = _unset,
    Object? customsNudge = _unset,
  }) {
    final current = getSettings();
    final next = BoardSettings(
      liveActivity: identical(liveActivity, _unset) ? current.liveActivity : liveActivity as bool?,
      timeToLeave: identical(timeToLeave, _unset) ? current.timeToLeave : timeToLeave as bool?,
      travelMinutes: identical(travelMinutes, _unset) ? current.travelMinutes : travelMinutes as int?,
      customsNudge: identical(customsNudge, _unset) ? current.customsNudge : customsNudge as bool?,
    );
    _store.writeJson(StorageKeys.departureBoardSettings, next.toJson());
    return next;
  }
}

final boardSettingsStoreProvider = Provider<BoardSettingsStore>((ref) => BoardSettingsStore(ref.watch(recordStoreProvider)));

/// The settings, rebuilt whenever they are saved.
final boardSettingsProvider = Provider<BoardSettings>((ref) {
  watchRecords(ref, [StorageKeys.departureBoardSettings]);
  return ref.watch(boardSettingsStoreProvider).getSettings();
});
