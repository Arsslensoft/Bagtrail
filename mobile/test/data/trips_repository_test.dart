import 'dart:convert';
import 'dart:io';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

final _defaultColor = luggageColors[0].hex;

final _uuidV4 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
final _t0 = DateTime.utc(2026, 10, 1, 9);
final _t1 = DateTime.utc(2026, 10, 2, 9);

/// Throws [NotFoundError] with exactly [message].
Matcher _notFound(String message) => throwsA(isA<NotFoundError>().having((e) => e.message, 'message', message));

/// Throws [ImportError] with exactly [message].
Matcher _importError(String message) => throwsA(isA<ImportError>().having((e) => e.message, 'message', message));

void main() {
  late RecordStore store;
  late TripsRepository repo;
  late DateTime now;

  setUp(() {
    // Each test starts from a fresh store with nothing in it.
    store = RecordStore.memory();
    now = _t0;
    repo = TripsRepository(store, now: () => now);
  });

  test('keeps the fields a newer version wrote, through every save', () {
    store.writeJson(StorageKeys.trips, [
      {'id': 't1', 'name': 'Lisbon', 'color': '#F43F5E', 'createdAt': '', 'updatedAt': '', 'rating': 4},
    ]);
    store.writeJson(StorageKeys.luggages, [
      {
        'id': 'b1',
        'tripId': 't1',
        'name': 'Case',
        'color': '#7C3AED',
        'createdAt': '',
        'updatedAt': '',
        'sealedAt': 'gate',
        'products': [
          {'id': 'p1', 'barcode': 'item:hat', 'name': 'Hat', 'quantity': 1, 'addedAt': '', 'checked': true},
        ],
      },
    ]);

    repo.updateTrip('t1', (trip) => trip.copyWith(name: 'Lisboa'));
    repo.updateLuggage('b1', (bag) => bag.copyWith(name: 'Big case'));
    repo.updateProductQuantity('b1', 'p1', 3);
    repo.createLuggage(tripId: 't1', name: 'Another', color: '#7C3AED');

    expect(store.readJson(StorageKeys.trips), [containsPair('rating', 4)]);
    final bag = (store.readJson(StorageKeys.luggages)! as List).first as Map<String, Object?>;
    expect(bag, containsPair('sealedAt', 'gate'));
    expect(bag['products'], [allOf(containsPair('quantity', 3), containsPair('checked', true))]);
  });

  group('trips', () {
    test('starts empty, and treats corrupt data as empty', () {
      expect(repo.trips(), isEmpty);

      store.set(StorageKeys.trips, '{not json');

      expect(repo.trips(), isEmpty);
    });

    test('creates a trip with an id and timestamps, and persists it', () {
      final trip = repo.createTrip(name: 'Tokyo', color: '#06B6D4', toAirportCode: 'HND');

      expect([trip.name, trip.color, trip.toAirportCode], ['Tokyo', '#06B6D4', 'HND']);
      expect(trip.id, matches(_uuidV4));
      expect(trip.createdAt, isoString(_t0));
      expect(trip.updatedAt, isoString(_t0));
      expect(repo.tripById(trip.id)?.toJson(), trip.toJson());
      expect(store.readJson(StorageKeys.trips), [trip.toJson()]);
    });

    // The TypeScript test checked a fallback for when crypto.randomUUID is
    // missing (plain HTTP on the web); here every id comes from one generator.
    test('gives each trip its own v4 UUID', () {
      final ids = [repo.createTrip(name: 'A', color: '#000').id, repo.createTrip(name: 'B', color: '#000').id];

      expect(ids[0], matches(_uuidV4));
      expect(ids[1], matches(_uuidV4));
      expect(ids[0], isNot(ids[1]));
    });

    test('updates a trip, keeping createdAt and bumping updatedAt', () {
      final trip = repo.createTrip(name: 'Tokyo', color: '#06B6D4');
      now = _t1;

      final updated = repo.updateTrip(trip.id, (t) => t.copyWith(name: 'Tokyo & Kyoto'));

      expect([updated.id, updated.name, updated.color], [trip.id, 'Tokyo & Kyoto', '#06B6D4']);
      expect(updated.createdAt, isoString(_t0));
      expect(updated.updatedAt, isoString(_t1));
      expect(repo.tripById(trip.id)?.toJson(), updated.toJson());
    });

    test('refuses to update a trip that does not exist', () {
      expect(() => repo.updateTrip('missing', (t) => t.copyWith(name: 'x')), _notFound('Trip missing not found'));
    });

    test('deletes a trip together with its bags only', () {
      repo
        ..saveTrips([makeTrip(id: 'a'), makeTrip(id: 'b')])
        ..saveLuggages([makeLuggage(id: 'a-1', tripId: 'a'), makeLuggage(id: 'a-2', tripId: 'a'), makeLuggage(id: 'b-1', tripId: 'b')])
        ..deleteTrip('a');

      expect([for (final t in repo.trips()) t.id], ['b']);
      expect([for (final l in repo.luggages()) l.id], ['b-1']);
    });
  });

  group('luggages', () {
    test('creates an empty bag for a trip', () {
      final bag = repo.createLuggage(tripId: 'trip-1', name: 'Carry-on', color: '#7C3AED');

      expect([bag.tripId, bag.name, bag.products], ['trip-1', 'Carry-on', isEmpty]);
      expect(repo.luggageById(bag.id)?.toJson(), bag.toJson());
    });

    test('lists the bags of one trip', () {
      repo.saveLuggages([makeLuggage(id: '1', tripId: 'a'), makeLuggage(id: '2', tripId: 'b'), makeLuggage(id: '3', tripId: 'a')]);

      expect([for (final l in repo.luggagesByTrip('a')) l.id], ['1', '3']);
    });

    test('updates and deletes a bag', () {
      repo.saveLuggages([makeLuggage(id: 'bag-1'), makeLuggage(id: 'bag-2')]);

      final updated = repo.updateLuggage('bag-1', (l) => l.copyWith(baggageTag: '0057123456'));
      expect(updated.baggageTag, '0057123456');
      expect(updated.updatedAt, isoString(_t0));

      repo.deleteLuggage('bag-1');
      expect([for (final l in repo.luggages()) l.id], ['bag-2']);
    });

    test('refuses to update a bag that does not exist', () {
      expect(() => repo.updateLuggage('missing', (l) => l.copyWith(name: 'x')), _notFound('Luggage missing not found'));
    });

    test('tells bags that failed to read from no bags, for the start-up sweeps', () async {
      expect(repo.readableLuggages(), isEmpty, reason: 'never set: no bags');
      repo.saveLuggages([makeLuggage(id: 'bag-1')]);
      expect([for (final l in repo.readableLuggages()!) l.id], ['bag-1']);

      store.set(StorageKeys.luggages, '[{"id": "bag-1"');
      expect(repo.luggages(), isEmpty);
      expect(repo.readableLuggages(), isNull, reason: 'not JSON');
      store.set(StorageKeys.luggages, '{"bag-1": {}}');
      expect(repo.readableLuggages(), isNull, reason: 'not a list');

      // A file on disk that can't be read, as when it can't be decrypted.
      final dir = await Directory.systemTemp.createTemp('trips-repository');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/luggages_data.json').writeAsBytes([0xff, 0xfe]);
      final onDisk = TripsRepository(await RecordStore.open(dir), now: () => now);
      expect(onDisk.luggages(), isEmpty);
      expect(onDisk.readableLuggages(), isNull);
    });
  });

  group('products in a bag', () {
    setUp(
      () => repo.saveLuggages([
        makeLuggage(
          id: 'bag-1',
          change: (l) => l.copyWith(updatedAt: '2020-01-01T00:00:00.000Z'),
        ),
      ]),
    );

    const scanned = Product(id: '', barcode: '3017620422003', name: 'Nutella', quantity: 1, addedAt: '');

    test('adds a new product with an id and timestamp, and touches the bag', () {
      final product = repo.addProduct('bag-1', scanned);

      expect(
        [product.barcode, product.name, product.quantity, product.addedAt, product.updatedAt],
        ['3017620422003', 'Nutella', 1, isoString(_t0), isoString(_t0)],
      );
      expect(product.id, matches(_uuidV4));
      final bag = repo.luggageById('bag-1')!;
      expect([for (final p in bag.products) p.toJson()], [product.toJson()]);
      expect(bag.updatedAt, isoString(_t0));
    });

    test('counts a repeat scan of the same barcode as one more of the same product', () {
      final first = repo.addProduct('bag-1', scanned);
      now = _t1;
      final second = repo.addProduct('bag-1', scanned.copyWith(name: 'ignored'));

      expect(second.id, first.id);
      expect(second.quantity, 2);
      expect(second.name, 'Nutella');
      expect([second.addedAt, second.updatedAt], [isoString(_t0), isoString(_t1)]);
      expect(repo.luggageById('bag-1')!.products, hasLength(1));
    });

    test('counts all of an item brought in from another bag into the same barcode', () {
      final first = repo.addProduct('bag-1', scanned);
      final merged = repo.addProduct('bag-1', scanned.copyWith(quantity: 3), addQuantity: true);

      expect([merged.id, merged.quantity], [first.id, 4]);
      expect(repo.luggageById('bag-1')!.products, hasLength(1));
    });

    test('keeps the first photo of a product, and fills one in if it had none', () {
      repo.addProduct('bag-1', scanned);
      final withPhoto = repo.addProduct('bag-1', scanned.copyWith(imageUrl: 'data:first'));
      final again = repo.addProduct('bag-1', scanned.copyWith(imageUrl: 'data:second'));

      expect(withPhoto.imageUrl, 'data:first');
      expect(again.imageUrl, 'data:first');
    });

    test('keeps the first item photo when an item without a barcode is added again', () {
      const item = Product(id: '', barcode: 'item:t-shirt', name: 'T-shirt', quantity: 1, addedAt: '');
      repo
        ..addProduct('bag-1', item)
        ..addProduct('bag-1', item.copyWith(photoId: 'first'));
      final again = repo.addProduct('bag-1', item.copyWith(photoId: 'second'));

      expect([again.quantity, again.photoId], [3, 'first']);
    });

    test('refuses to add to a bag that does not exist', () {
      expect(() => repo.addProduct('missing', scanned), _notFound('Luggage missing not found'));
    });

    test('removes a product', () {
      final product = repo.addProduct('bag-1', scanned);

      repo.removeProduct('bag-1', product.id);

      expect(repo.luggageById('bag-1')!.products, isEmpty);
    });

    test('sets a quantity, and removes the product at zero or below', () {
      final a = repo.addProduct('bag-1', scanned);
      final b = repo.addProduct('bag-1', scanned.copyWith(barcode: '5449000000996'));

      now = _t1;
      repo.updateProductQuantity('bag-1', a.id, 5);
      final changed = repo.luggageById('bag-1')!.products.firstWhere((p) => p.id == a.id);
      expect([changed.quantity, changed.updatedAt], [5, isoString(_t1)]);

      repo
        ..updateProductQuantity('bag-1', a.id, 0)
        ..updateProductQuantity('bag-1', b.id, -1);
      expect(repo.luggageById('bag-1')!.products, isEmpty);
    });

    test('edits product details without changing its identity', () {
      final product = repo.addProduct('bag-1', scanned.copyWith(resolved: false));
      now = _t1;

      final updated = repo.updateProduct('bag-1', product.id, (p) => p.copyWith(name: 'Nutella 400g', brand: 'Ferrero', resolved: true));

      expect(
        updated.toJson(),
        product.copyWith(name: 'Nutella 400g', brand: 'Ferrero', resolved: true, updatedAt: isoString(_t1)).toJson(),
      );
      expect(repo.luggageById('bag-1')!.products[0].toJson(), updated.toJson());
    });

    test('reports a missing bag or product', () {
      expect(() => repo.updateProductQuantity('bag-1', 'nope', 1), _notFound('Product nope not found'));
      expect(() => repo.updateProduct('bag-1', 'nope', (p) => p), _notFound('Product nope not found'));
      expect(() => repo.removeProduct('missing', 'nope'), _notFound('Luggage missing not found'));
    });

    test('puts a removed item back under its old id, stamped as changed now', () {
      final product = repo.addProduct('bag-1', scanned);
      repo.removeProduct('bag-1', product.id);
      now = _t1;

      repo.restoreProduct('bag-1', product, index: 0);

      final [back] = repo.luggageById('bag-1')!.products;
      expect(back.toJson(), product.copyWith(updatedAt: isoString(_t1)).toJson());
    });
  });

  group('trip export and import', () {
    final trip = makeTrip(
      id: 'trip-1',
      name: 'Tokyo',
      change: (t) => t.copyWith(
        description: 'Spring',
        direction: TripDirection.outgoing,
        flightNumber: 'NH212',
        fromAirportCode: 'LHR',
        toAirportCode: 'HND',
        departureAt: '2026-04-01T11:00:00.000Z',
        arrivalAt: '2026-04-02T07:00:00.000Z',
      ),
    );
    final bag = makeLuggage(
      id: 'bag-1',
      tripId: 'trip-1',
      products: [
        makeProduct(
          id: 'p-1',
          quantity: 2,
          change: (p) => p.copyWith(brand: 'Ferrero'),
        ),
      ],
      change: (l) => l.copyWith(baggageTag: '0205123456'),
    );

    setUp(() {
      repo
        ..saveTrips([trip, makeTrip(id: 'other')])
        ..saveLuggages([bag, makeLuggage(id: 'other-bag', tripId: 'other')]);
    });

    /// The export as another phone reads it: through JSON text.
    Object? throughFile(Map<String, Object?> export) => jsonDecode(jsonEncode(export));

    test('exports a trip with only its own bags', () {
      expect(repo.exportTrip('trip-1'), {
        'app': 'lo-trip',
        'v': 1,
        'exportedAt': isoString(_t0),
        'trip': trip.toJson(),
        'luggages': [bag.toJson()],
      });
    });

    test('exports a single bag', () {
      expect(repo.exportLuggage('bag-1'), {'app': 'lo-bag', 'v': 1, 'exportedAt': isoString(_t0), 'luggage': bag.toJson()});
    });

    test('leaves out the boarding pass, pictures and unknown fields, which a shared file needn’t carry', () {
      const pass = 'M1DOE/JANE            EABC123 LISCDGTP 0434 300Y012A0001 100';
      store.writeJson(StorageKeys.luggages, [
        {
          ...bag
              .copyWith(
                boardingPass: pass,
                products: [bag.products[0].copyWith(photoId: 'photo-1', imageUrl: 'data:image/jpeg;base64,/9j/4AAQ')],
              )
              .toJson(),
          'sealedAt': 'gate',
        },
      ]);
      store.writeJson(StorageKeys.trips, [
        {...trip.toJson(), 'rating': 4},
      ]);

      for (final export in [repo.exportTrip('trip-1'), repo.exportLuggage('bag-1')]) {
        final text = jsonEncode(export);
        for (final secret in [pass, 'photo-1', 'data:image', 'sealedAt', 'rating']) {
          expect(text, isNot(contains(secret)), reason: secret);
        }
        expect(text, contains('0205123456'), reason: 'the tag number stays');
      }
      // The bag on this phone keeps all of it.
      expect(repo.luggageById('bag-1')!.boardingPass, pass);
      expect(repo.luggageById('bag-1')!.products[0].photoId, 'photo-1');

      final imported = repo.importTrip(throughFile(repo.exportTrip('trip-1')));
      final [importedBag] = repo.luggagesByTrip(imported.id);
      expect([importedBag.boardingPass, importedBag.products[0].imageUrl], [null, null]);
    });

    test('refuses to export what does not exist', () {
      expect(() => repo.exportTrip('missing'), _notFound('Trip missing not found'));
      expect(() => repo.exportLuggage('missing'), _notFound('Luggage missing not found'));
    });

    test('imports an exported trip as a new copy with fresh ids', () {
      final file = throughFile(repo.exportTrip('trip-1'));
      now = _t1;

      final imported = repo.importTrip(file);

      expect(imported.toJson(), {...trip.toJson(), 'id': imported.id, 'createdAt': isoString(_t1), 'updatedAt': isoString(_t1)});
      expect(imported.id, matches(_uuidV4));
      expect(imported.id, isNot('trip-1'));
      expect(repo.trips(), hasLength(3));

      final [importedBag] = repo.luggagesByTrip(imported.id);
      expect([importedBag.name, importedBag.baggageTag, importedBag.tripId], ['Carry-on', '0205123456', imported.id]);
      expect(importedBag.id, isNot('bag-1'));
      expect(
        [for (final p in importedBag.products) p.toJson()],
        [
          {...bag.products[0].toJson(), 'id': importedBag.products[0].id, 'updatedAt': isoString(_t1)},
        ],
      );
      expect(importedBag.products[0].id, matches(_uuidV4));
      expect(importedBag.products[0].id, isNot('p-1'));
      // The original trip and its bag are untouched.
      expect([for (final l in repo.luggagesByTrip('trip-1')) l.toJson()], [bag.toJson()]);
    });

    test('carries the gate, the terminal and a delay through a file', () {
      repo.saveTrips([
        makeTrip(
          change: (t) => t.copyWith(
            departureAt: '2026-10-13T12:00:00.000Z',
            estimatedDepartureAt: '2026-10-13T13:10:00.000Z',
            gate: 'K32',
            terminal: '2E',
          ),
        ),
      ]);

      final imported = repo.importTrip(throughFile(repo.exportTrip('trip-1')));

      expect(
        [imported.gate, imported.terminal, imported.estimatedDepartureAt, imported.departureAt],
        ['K32', '2E', '2026-10-13T13:10:00.000Z', '2026-10-13T12:00:00.000Z'],
      );
    });

    test("carries the flight's time zones through a file", () {
      repo.saveTrips([
        makeTrip(
          change: (t) => t.copyWith(departureAt: '2026-11-02T01:30:00.000Z', departureZone: 'Asia/Tokyo', arrivalZone: 'Europe/Paris'),
        ),
      ]);

      final imported = repo.importTrip(throughFile(repo.exportTrip('trip-1')));

      expect([imported.departureZone, imported.arrivalZone], ['Asia/Tokyo', 'Europe/Paris']);
    });

    test('reads the new fields back as saved, and leaves them out when unset', () {
      final trip = makeTrip(
        change: (t) => t.copyWith(gate: 'B4', terminal: '1', estimatedDepartureAt: '2026-10-13T13:10:00.000Z'),
      );
      expect(Trip.fromJson(trip.toJson()).toJson(), trip.toJson());
      expect(makeTrip().toJson().keys, isNot(containsAll(['gate', 'terminal', 'estimatedDepartureAt'])));
      expect(trip.copyWith(gate: null).gate, isNull);
    });

    // Whole numbers on purpose: copyWith used to throw on 23 where it expected 23.0.
    test('carries item values and weights and the bag limits, but not photos, which stay on this device', () {
      repo.updateLuggage(
        'bag-1',
        (l) => l.copyWith(
          kind: LuggageKind.checked,
          emptyWeightKg: 3.8,
          allowanceKg: 23,
          products: [
            makeProduct(
              id: 'p-1',
              change: (p) => p.copyWith(
                value: 12.5,
                currency: 'EUR',
                purchasedAt: '2026-03-01',
                boughtOnTrip: true,
                weightGrams: 400,
                volumeMl: 350,
                netContent: '350 g',
                photoId: 'photo-1',
              ),
            ),
          ],
        ),
      );
      final imported = repo.importTrip(throughFile(repo.exportTrip('trip-1')));

      final [importedBag] = repo.luggagesByTrip(imported.id);
      expect([importedBag.kind, importedBag.emptyWeightKg, importedBag.allowanceKg], [LuggageKind.checked, 3.8, 23]);
      final product = importedBag.products[0];
      expect(
        [
          product.value,
          product.currency,
          product.purchasedAt,
          product.boughtOnTrip,
          product.weightGrams,
          product.volumeMl,
          product.netContent,
        ],
        [12.5, 'EUR', '2026-03-01', true, 400, 350, '350 g'],
      );
      expect(product.photoId, isNull);
    });

    for (final (label, payload, message) in <(String, Object?, String)>[
      ('null', null, 'Invalid import file'),
      ('a string', 'trip', 'Invalid import file'),
      ('a bag export', {'app': 'lo-bag', 'v': 1, 'luggage': <String, Object?>{}}, 'Unsupported import file format'),
      (
        'a newer version',
        {'app': 'lo-trip', 'v': 2, 'trip': <String, Object?>{}, 'luggages': <Object?>[]},
        'Unsupported import file format',
      ),
      ('no trip', {'app': 'lo-trip', 'v': 1, 'luggages': <Object?>[]}, 'Import file is missing trip data'),
      (
        'bags that are not a list',
        {
          'app': 'lo-trip',
          'v': 1,
          'trip': {'name': 'x'},
          'luggages': <String, Object?>{},
        },
        'Import file is missing trip data',
      ),
      (
        'a blank trip name',
        {
          'app': 'lo-trip',
          'v': 1,
          'trip': {'name': '   '},
          'luggages': <Object?>[],
        },
        'Trip name is required in import file',
      ),
    ]) {
      test('rejects $label', () {
        expect(() => repo.importTrip(payload), _importError(message));
        expect(repo.trips(), hasLength(2));
      });
    }

    test('cleans up malformed fields instead of importing them', () {
      final imported = repo.importTrip({
        'app': 'lo-trip',
        'v': 1,
        'trip': {'name': '  Rome  ', 'color': 42, 'direction': 'sideways', 'flightNumber': 123},
        'luggages': [
          'not a bag',
          {
            'name': '  ',
            'color': '#10B981',
            'products': [
              {'barcode': 'a', 'quantity': 0},
              {'barcode': 'b', 'quantity': -3},
              {'barcode': 'c', 'quantity': double.nan},
              {
                'barcode': 'd',
                'quantity': 2.7,
                'name': 'Pasta',
                'resolved': 'yes',
                'value': -4,
                'currency': 7,
                'weightGrams': 'heavy',
                'boughtOnTrip': 'yes',
              },
              {'name': 'no barcode'},
              null,
            ],
          },
          {'name': 'Backpack', 'products': 'none', 'kind': 'trunk', 'emptyWeightKg': double.nan, 'allowanceKg': '23'},
        ],
      });

      expect([imported.name, imported.color], ['Rome', _defaultColor]);
      expect(imported.direction, isNull);
      expect(imported.flightNumber, isNull);

      final bags = repo.luggagesByTrip(imported.id);
      expect(
        [
          for (final b in bags) [b.name, b.color],
        ],
        [
          ['Imported bag', '#10B981'],
          ['Backpack', _defaultColor],
        ],
      );
      expect(
        [
          for (final p in bags[0].products) [p.barcode, p.name, p.quantity, p.resolved],
        ],
        [
          ['a', 'Unknown item', 1, null],
          ['b', 'Unknown item', 1, null],
          ['c', 'Unknown item', 1, null],
          ['d', 'Pasta', 2, null],
        ],
      );
      final pasta = bags[0].products[3];
      expect([pasta.value, pasta.currency, pasta.weightGrams, pasta.boughtOnTrip], [null, null, null, null]);
      expect(bags[1].products, isEmpty);
      expect([bags[1].kind, bags[1].emptyWeightKg, bags[1].allowanceKg], [null, null, null]);
    });
  });
}
