import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/tag_guard/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('changes only the setting given, and clears one given as null', () {
    final records = RecordStore.memory({StorageKeys.tagGuardSettings: '{"contact":{"name":"Sam"},"reminders":true}'});
    final settings = GuardSettingsStore(records);

    expect(settings.getGuardSettings().contact?.name, 'Sam');
    settings.updateGuardSettings(reminders: false);
    expect(records.readJson(StorageKeys.tagGuardSettings), {
      'contact': {'name': 'Sam'},
      'reminders': false,
    });
    settings.updateGuardSettings(contact: null);
    expect(records.readJson(StorageKeys.tagGuardSettings), {'reminders': false});
  });

  test('reads nothing saved, or something unreadable, as no settings', () {
    expect(GuardSettingsStore(RecordStore.memory()).getGuardSettings().toJson(), isEmpty);
    expect(GuardSettingsStore(RecordStore.memory({StorageKeys.tagGuardSettings: 'not json'})).getGuardSettings().toJson(), isEmpty);
    final nameless = RecordStore.memory({StorageKeys.tagGuardSettings: '{"contact":{"name":" "}}'});
    expect(GuardSettingsStore(nameless).getGuardSettings().contact, isNull);
  });

  test('keeps settings across calls', () {
    final settings = GuardSettingsStore(RecordStore.memory({StorageKeys.tagGuardSettings: '{}'}))
      ..updateGuardSettings(reminders: true)
      ..updateGuardSettings(contact: const TrustedContact(name: 'Maria'));
    expect(settings.getGuardSettings().toJson(), {
      'reminders': true,
      'contact': {'name': 'Maria'},
    });
  });
}
