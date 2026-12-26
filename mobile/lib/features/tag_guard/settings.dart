/// Tag guard settings that hold across trips, in the `tag_guard_settings`
/// record.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../core/storage/record_store.dart';

const _unset = Object();

/// Who the record usually goes to, by name: the message with it greets them.
/// The app keeps no number or address, since the traveller picks both the
/// app and the person in the share sheet.
class TrustedContact {
  const TrustedContact({required this.name});

  static TrustedContact? fromJson(Object? json) {
    final name = asString(asMap(json)?['name'])?.trim() ?? '';
    return name.isEmpty ? null : TrustedContact(name: name);
  }

  final String name;

  JsonMap toJson() => {'name': name};
}

class GuardSettings {
  const GuardSettings({this.contact, this.reminders, this.photoNoteSeen});

  static GuardSettings fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    return GuardSettings(
      contact: TrustedContact.fromJson(map['contact']),
      reminders: asBool(map['reminders']),
      photoNoteSeen: asBool(map['photoNoteSeen']),
    );
  }

  final TrustedContact? contact;

  /// Remind the traveller at the airport. Unset until they choose.
  final bool? reminders;

  /// Whether the traveller has read the note on photos and filming at airports.
  final bool? photoNoteSeen;

  JsonMap toJson() => compactJson({'contact': contact?.toJson(), 'reminders': reminders, 'photoNoteSeen': photoNoteSeen});
}

/// Reads and changes the settings.
class GuardSettingsStore {
  GuardSettingsStore(this._store);

  final RecordStore _store;

  GuardSettings getGuardSettings() => GuardSettings.fromJson(_store.readJson(StorageKeys.tagGuardSettings));

  /// Changes the settings given; one given as null is cleared, one left out stays.
  GuardSettings updateGuardSettings({Object? contact = _unset, Object? reminders = _unset, Object? photoNoteSeen = _unset}) {
    final current = getGuardSettings();
    final next = GuardSettings(
      contact: identical(contact, _unset) ? current.contact : contact as TrustedContact?,
      reminders: identical(reminders, _unset) ? current.reminders : reminders as bool?,
      photoNoteSeen: identical(photoNoteSeen, _unset) ? current.photoNoteSeen : photoNoteSeen as bool?,
    );
    _store.writeJson(StorageKeys.tagGuardSettings, next.toJson());
    return next;
  }
}

final guardSettingsStoreProvider = Provider<GuardSettingsStore>((ref) => GuardSettingsStore(ref.watch(recordStoreProvider)));

/// The settings, rebuilt whenever they are saved.
final guardSettingsProvider = Provider<GuardSettings>((ref) {
  watchRecords(ref, [StorageKeys.tagGuardSettings]);
  return ref.watch(guardSettingsStoreProvider).getGuardSettings();
});
