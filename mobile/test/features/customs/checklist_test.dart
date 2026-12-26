import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/customs/advisor.dart';
import 'package:bagtrail/features/customs/checklist.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A full check recommendation about [items], with a topic unless it is null.
CustomsRecommendation _rec({
  String title = "Don't bring the Adderall",
  CustomsSeverity severity = CustomsSeverity.high,
  List<String> items = const ['Adderall XR 20mg capsules'],
  String? topic = 'medicine',
}) =>
    CustomsRecommendation(severity: severity, title: title, action: 'Leave it at home.', rationale: '', relatedItems: items, topic: topic);

// customsChecklist.ts has no TypeScript test; these hold what it does.
void main() {
  late AppStorage storage;
  late ProviderContainer container;

  setUp(() {
    storage = AppStorage.memory();
    container = ProviderContainer(overrides: [appStorageProvider.overrideWithValue(storage)]);
    addTearDown(container.dispose);
  });

  group('customs checklist', () {
    test('ticks recommendations off per trip, and back on', () {
      final checklist = container.read(customsChecklistStoreProvider);
      final subscription = container.listen(customsChecklistProvider('trip-1'), (_, _) {});

      expect(checklist.setCustomsChecklistItem('trip-1', 'Declare food', true), {'Declare food': true});
      checklist.setCustomsChecklistItem('trip-2', 'Carry receipts', true);
      expect(subscription.read(), {'Declare food': true});

      expect(checklist.setCustomsChecklistItem('trip-1', 'Declare food', false), isEmpty);
      expect(storage.records.readJson(StorageKeys.customsChecklist), {
        'trip-1': <String, Object?>{},
        'trip-2': {'Carry receipts': true},
      });
    });

    test('treats a corrupt record as empty', () {
      storage.records.set(StorageKeys.customsChecklist, '{oops');
      expect(container.read(customsChecklistStoreProvider).getCustomsChecklist('trip-1'), isEmpty);
    });

    test('ticks two recommendations with the same topic, severity and items separately', () {
      final keys = checklistKeys([_rec(), _rec(title: 'Carry a doctor’s letter')]);
      final checklist = container.read(customsChecklistStoreProvider)..setCustomsChecklistItem('trip-1', keys.first, true);

      expect([for (final key in keys) checklist.getCustomsChecklist('trip-1')[key] ?? false], [true, false]);
    });
  });

  group('checklistKey', () {
    test('keeps a full check tick through a re-run that words the same advice differently', () {
      expect(checklistKey(_rec(title: 'Adderall is banned in Japan')), checklistKey(_rec()));
      expect(checklistKey(_rec()), 'topic:medicine|high|Adderall XR 20mg capsules');
    });

    test('does not depend on the order the items are named in', () {
      expect(
        checklistKey(_rec(items: ['Sudafed Decongestant', 'Ibuprofen 400mg'])),
        checklistKey(_rec(items: ['Ibuprofen 400mg', 'Sudafed Decongestant'])),
      );
    });

    test('drops the tick when the advice names another item too', () {
      expect(checklistKey(_rec(items: ['Ibuprofen 400mg', 'Sudafed Decongestant'])), isNot(checklistKey(_rec(items: ['Ibuprofen 400mg']))));
    });

    test('drops the tick when the same topic and items get another severity', () {
      expect(checklistKey(_rec(severity: CustomsSeverity.high)), isNot(checklistKey(_rec(severity: CustomsSeverity.low))));
    });

    test('keeps a tick by title for the basic check, Apple Intelligence and results stored before topics', () {
      expect(checklistKey(_rec(title: 'Review medicine restrictions', topic: null)), 'Review medicine restrictions');
      final stored = CustomsRecommendation.fromJson({
        'severity': 'high',
        'title': "Don't bring the Adderall",
        'action': 'Leave it at home.',
        'rationale': '',
        'relatedItems': ['Adderall XR 20mg capsules'],
      });
      expect(checklistKey(stored), "Don't bring the Adderall");
    });
  });

  group('checklistKeys', () {
    test('numbers the second and later recommendations sharing a key, in answer order', () {
      final medicine = checklistKey(_rec());
      expect(
        checklistKeys([
          _rec(),
          _rec(topic: 'alcohol', items: ['Penfolds Shiraz 750ml']),
          _rec(title: 'Carry a doctor’s letter'),
          _rec(title: 'Review medicine restrictions', topic: null),
          _rec(title: 'Pack it in its box'),
        ]),
        [medicine, 'topic:alcohol|high|Penfolds Shiraz 750ml', '$medicine#2', 'Review medicine restrictions', '$medicine#3'],
      );
    });
  });
}
