import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fields a newer version of the app might write.
const _newer = {
  'rating': 4,
  'tags': ['beach'],
  'origin': {'by': 'scan'},
};

void main() {
  test('a trip, a bag and an item keep the fields they don’t know, through a change', () {
    final trip = Trip.fromJson({'id': 't1', 'name': 'Lisbon', 'color': '#F43F5E', 'createdAt': '', 'updatedAt': '', ..._newer});
    expect(trip.copyWith(name: 'Lisboa').toJson(), {
      'id': 't1',
      'name': 'Lisboa',
      'color': '#F43F5E',
      'createdAt': '',
      'updatedAt': '',
      ..._newer,
    });

    final bag = Luggage.fromJson({
      'id': 'b1',
      'tripId': 't1',
      'name': 'Case',
      'color': '#7C3AED',
      'createdAt': '',
      'updatedAt': '',
      'products': [
        {'id': 'p1', 'barcode': 'item:hat', 'name': 'Hat', 'quantity': 1, 'addedAt': '', ..._newer},
      ],
      ..._newer,
    });
    final changed = bag.copyWith(name: 'Big case', products: [bag.products.single.copyWith(quantity: 2)]).toJson();
    expect(changed, containsPair('name', 'Big case'));
    expect(changed, containsPair('rating', 4));
    expect(changed['products'], [
      {'id': 'p1', 'barcode': 'item:hat', 'name': 'Hat', 'quantity': 2, 'addedAt': '', ..._newer},
    ]);
  });

  test('every field this version writes is one it reads, so none comes back as unknown', () {
    const product = Product(
      id: 'p1',
      barcode: '3017620422003',
      name: 'Nutella',
      quantity: 2,
      addedAt: 'a',
      updatedAt: 'b',
      brand: 'Ferrero',
      description: 'Spread',
      imageUrl: 'https://example.com/n.jpg',
      resolved: true,
      value: 4.5,
      currency: 'EUR',
      purchasedAt: '2026-10-01',
      boughtOnTrip: true,
      weightGrams: 400,
      volumeMl: 350,
      netContent: '400 g',
      photoId: 'photo',
    );
    const bag = Luggage(
      id: 'b1',
      tripId: 't1',
      name: 'Case',
      color: '#7C3AED',
      createdAt: 'a',
      updatedAt: 'b',
      products: [product],
      description: 'Blue',
      baggageTag: '0123456789',
      boardingPass: 'M1',
      kind: LuggageKind.checked,
      emptyWeightKg: 3,
      allowanceKg: 23,
    );
    const trip = Trip(
      id: 't1',
      name: 'Lisbon',
      color: '#F43F5E',
      createdAt: 'a',
      updatedAt: 'b',
      description: 'Sun',
      direction: TripDirection.outgoing,
      flightNumber: 'TP123',
      fromAirportCode: 'LHR',
      toAirportCode: 'LIS',
      departureAt: 'c',
      arrivalAt: 'd',
      estimatedDepartureAt: 'e',
      departureZone: 'Europe/London',
      arrivalZone: 'Europe/Lisbon',
      gate: 'B32',
      terminal: '2',
      outboundTripId: 't0',
    );

    expect(Product.fromJson(product.toJson()).extra, isEmpty);
    expect(Luggage.fromJson(bag.toJson()).extra, isEmpty);
    expect(Trip.fromJson(trip.toJson()).extra, isEmpty);
  });

  test("a trip's time zones go through its JSON and its copies, and can be cleared", () {
    final trip = Trip.fromJson({
      'id': 't1',
      'name': 'Tokyo',
      'color': '#F43F5E',
      'createdAt': '',
      'updatedAt': '',
      'departureAt': '2026-11-02T01:30:00.000Z',
      'departureZone': 'Asia/Tokyo',
      'arrivalZone': 'Europe/Paris',
    });
    expect((trip.departureZone, trip.arrivalZone), ('Asia/Tokyo', 'Europe/Paris'));
    expect(trip.toJson(), allOf(containsPair('departureZone', 'Asia/Tokyo'), containsPair('arrivalZone', 'Europe/Paris')));
    expect(trip.copyWith(name: 'Back').departureZone, 'Asia/Tokyo');
    expect(trip.copyWith(departureZone: null).toJson(), isNot(contains('departureZone')));

    // A trip from before trips kept zones has none, and writes none.
    final old = Trip.fromJson({'id': 't2', 'name': 'Lisbon', 'color': '#F43F5E', 'createdAt': '', 'updatedAt': ''});
    expect((old.departureZone, old.arrivalZone), (null, null));
    expect(old.toJson().keys, isNot(anyOf(contains('departureZone'), contains('arrivalZone'))));
  });
}
