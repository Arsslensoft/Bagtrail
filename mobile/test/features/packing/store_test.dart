import 'dart:convert';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/packing/packing.dart';
import 'package:bagtrail/features/packing/store.dart';
import 'package:bagtrail/features/packing/types.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

const _clothing = PackingCategory.clothing;
const _documents = PackingCategory.documents;

void main() {
  late RecordStore records;
  late PackingStore store;

  void seedTrips(List<Trip> trips) => TripsRepository(records).saveTrips(trips);

  setUp(() {
    records = RecordStore.memory();
    seedTrips([makeTrip(id: 'trip-1'), makeTrip(id: 'trip-2')]);
    records
      ..set(StorageKeys.packingLists, '{}')
      ..set(StorageKeys.packingTemplates, '[]');
    store = PackingStore(records, now: () => testNow);
  });

  group('packing lists', () {
    test('adds items once by name, keeping the tick and taking the larger quantity', () {
      final first = store.addPackingItems('trip-1', const [
        NewPackingItem(name: 'Socks', quantity: 3, category: _clothing),
        NewPackingItem(name: ' Passport ', quantity: 1, category: _documents),
        NewPackingItem(name: '  ', quantity: 1, category: PackingCategory.other),
      ]);
      expect(first.added, 2);
      final socks = first.list.items[0];
      store.updatePackingItem('trip-1', socks.id, (item) => item.copyWith(ticked: true));

      final second = store.addPackingItems('trip-1', const [
        NewPackingItem(name: 'sock', quantity: 5, category: PackingCategory.other),
        NewPackingItem(name: 'passport', quantity: 1, category: _documents),
        NewPackingItem(name: 'Rain jacket', quantity: 1, category: _clothing, reason: 'Rain on 2 days'),
      ]);

      expect(second.added, 1);
      expect(
        [for (final i in store.getPackingList('trip-1').items) (i.name, i.quantity, i.category, i.ticked, i.reason)],
        [
          ('Socks', 5, _clothing, true, null),
          ('Passport', 1, _documents, null, null),
          ('Rain jacket', 1, _clothing, null, 'Rain on 2 days'),
        ],
      );
    });

    test('keeps each trip to its own list and drops the lists of deleted trips', () {
      store.addPackingItems('trip-1', const [NewPackingItem(name: 'Socks', quantity: 1, category: _clothing)]);
      store.addPackingItems('trip-2', const [NewPackingItem(name: 'Hat', quantity: 1, category: _clothing)]);
      expect([for (final i in store.getPackingList('trip-2').items) i.name], ['Hat']);

      seedTrips([makeTrip(id: 'trip-1')]);
      final list = store.addPackingItems('trip-1', const [NewPackingItem(name: 'Belt', quantity: 1, category: _clothing)]).list;

      expect((jsonDecode(records.get(StorageKeys.packingLists)!) as Map).keys, ['trip-1']);
      expect([for (final i in store.removePackingItem('trip-1', list.items[0].id).items) i.name], ['Belt']);
    });

    test('writes the record the Capacitor app wrote', () {
      store.addPackingItems('trip-1', const [NewPackingItem(name: 'Socks', quantity: 2, category: _clothing)]);
      final saved = jsonDecode(records.get(StorageKeys.packingLists)!) as Map<String, Object?>;
      final list = saved['trip-1']! as Map<String, Object?>;
      expect(list['updatedAt'], '2026-10-15T08:00:00.000Z');
      expect(list['items'], [
        {
          'name': 'Socks',
          'quantity': 2,
          'category': 'clothing',
          'id': (list['items']! as List<Object?>).cast<Map<String, Object?>>()[0]['id'],
        },
      ]);
    });

    test('reads an empty list for a trip without one', () {
      expect(store.getPackingList('trip-2').items, isEmpty);
      expect(store.getPackingList('trip-2').updatedAt, '1970-01-01T00:00:00.000Z');
    });
  });

  group('saved templates', () {
    test('saves the newest first, replaces one with the same name and deletes', () {
      store.saveTemplate('Beach week', const [NewPackingItem(name: 'Swimsuit', quantity: 2, category: _clothing, reason: 'not kept')]);
      store.saveTemplate('Ski', const [NewPackingItem(name: 'Goggles', quantity: 1, category: PackingCategory.gear)]);
      final templates = store.saveTemplate(' beach WEEK ', const [NewPackingItem(name: 'Flip-flops', quantity: 1, category: _clothing)]);

      expect(
        [
          for (final t in templates) [t.name, t.items],
        ],
        [
          [
            'beach WEEK',
            const [NewPackingItem(name: 'Flip-flops', quantity: 1, category: _clothing)],
          ],
          [
            'Ski',
            const [NewPackingItem(name: 'Goggles', quantity: 1, category: PackingCategory.gear)],
          ],
        ],
      );
      expect([for (final t in store.deleteTemplate(templates[1].id)) t.name], ['beach WEEK']);
      expect(store.getSavedTemplates(), hasLength(1));
    });
  });

  group('providers', () {
    test('rebuild the list after a write', () {
      final storage = memoryStorage();
      final container = ProviderContainer(overrides: testOverrides(storage: storage));
      addTearDown(container.dispose);
      TripsRepository(storage.records).saveTrips([makeTrip(id: 'trip-1')]);

      expect(container.read(packingListProvider('trip-1')).items, isEmpty);
      container.read(packingStoreProvider).addPackingItems('trip-1', const [
        NewPackingItem(name: 'Socks', quantity: 1, category: _clothing),
      ]);
      expect([for (final i in container.read(packingListProvider('trip-1')).items) i.name], ['Socks']);

      container.read(packingStoreProvider).saveTemplate('Mine', const [NewPackingItem(name: 'Hat', quantity: 1, category: _clothing)]);
      expect([for (final t in container.read(savedTemplatesProvider)) t.name], ['Mine']);
    });
  });

  group('packing status', () {
    test('counts an item packed once the bags hold all of it, or once ticked', () {
      final bags = [
        makeLuggage(
          name: 'Suitcase',
          products: [makeProduct(id: 'p1', barcode: 'item:socks', name: 'Socks', quantity: 2)],
        ),
      ];
      const items = [
        PackingItem(id: 'a', name: 'Socks', quantity: 3, category: _clothing),
        PackingItem(id: 'b', name: 'sock', quantity: 1, category: _clothing),
        PackingItem(id: 'c', name: 'Passport', quantity: 1, category: _documents, ticked: true),
      ];
      expect(
        [
          for (final s in packingStatus(items, bags)) [s.packed, s.inBags, s.bags],
        ],
        [
          [
            false,
            2,
            ['Suitcase'],
          ],
          [false, 0, <String>[]],
          [true, 0, <String>[]],
        ],
      );
    });

    test('puts a list item in a bag, or counts more of it', () {
      final trips = TripsRepository(records, now: () => testNow);
      trips.saveLuggages([makeLuggage(id: 'bag-1', tripId: 'trip-1')]);

      putInBag(trips, trips.luggageById('bag-1')!, ' Socks ', 2);
      putInBag(trips, trips.luggageById('bag-1')!, 'socks', 3);

      final products = trips.luggageById('bag-1')!.products;
      expect([for (final p in products) (p.barcode, p.name, p.quantity, p.resolved)], [('item:socks', 'Socks', 5, true)]);
    });

    test('offers other trips as templates, latest first', () {
      final trips = [
        makeTrip(
          id: 'now',
          change: (t) => t.copyWith(departureAt: '2026-11-01T08:00:00Z'),
        ),
        makeTrip(
          id: 'old',
          name: 'Rome',
          change: (t) => t.copyWith(departureAt: '2025-05-01T08:00:00Z'),
        ),
        makeTrip(
          id: 'recent',
          name: 'Oslo',
          change: (t) => t.copyWith(departureAt: '2026-02-01T08:00:00Z'),
        ),
        makeTrip(id: 'empty', name: 'Empty'),
      ];
      final bags = [
        makeLuggage(
          id: 'b1',
          tripId: 'old',
          products: [makeProduct(barcode: 'item:sun cream', name: 'Sun cream')],
        ),
        makeLuggage(
          id: 'b2',
          tripId: 'recent',
          products: [makeProduct(barcode: 'item:gloves', name: 'Gloves', quantity: 2)],
        ),
        makeLuggage(
          id: 'b3',
          tripId: 'now',
          products: [makeProduct(barcode: 'item:hat', name: 'Hat')],
        ),
      ];

      final templates = tripTemplates(trips, bags, 'now');

      expect([for (final t in templates) (t.id, t.name)], [('trip:recent', 'Oslo'), ('trip:old', 'Rome')]);
      expect(templates[0].items, const [NewPackingItem(name: 'Gloves', quantity: 2, category: _clothing)]);
      expect(templates[1].items, const [NewPackingItem(name: 'Sun cream', quantity: 1, category: PackingCategory.toiletries)]);
    });
  });
}
