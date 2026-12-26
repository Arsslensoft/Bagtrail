import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';

/// The time the fixtures were made, as in the Capacitor app's `test/fixtures.ts`.
const stamp = '2026-01-01T00:00:00.000Z';

Trip makeTrip({String id = 'trip-1', String name = 'Summer in Lisbon', String color = '#F43F5E', Trip Function(Trip trip)? change}) {
  final trip = Trip(id: id, name: name, color: color, createdAt: stamp, updatedAt: stamp);
  return change == null ? trip : change(trip);
}

Product makeProduct({
  String id = 'product-1',
  String barcode = '3017620422003',
  String name = 'Nutella',
  int quantity = 1,
  Product Function(Product product)? change,
}) {
  final product = Product(id: id, barcode: barcode, name: name, quantity: quantity, addedAt: stamp);
  return change == null ? product : change(product);
}

Luggage makeLuggage({
  String id = 'bag-1',
  String tripId = 'trip-1',
  String name = 'Carry-on',
  String color = '#7C3AED',
  List<Product> products = const [],
  Luggage Function(Luggage luggage)? change,
}) {
  final luggage = Luggage(id: id, tripId: tripId, name: name, color: color, createdAt: stamp, updatedAt: stamp, products: products);
  return change == null ? luggage : change(luggage);
}

/// The worked example from IATA Resolution 792 (BCBP), 60 characters.
const iataSampleBoardingPass = 'M1DESMARAIS/LUC       EABC123 YULFRAAC 0834 226F001A0025 100';

/// A mandatory-section BCBP string with the given first-leg fields.
String buildBoardingPass({
  String legs = '1',
  String name = 'DESMARAIS/LUC',
  String pnr = 'ABC123',
  String from = 'YUL',
  String to = 'FRA',
  String carrier = 'AC',
  String flight = '0834',
  String julian = '226',
  String compartment = 'F',
  String seat = '001A',
  String sequence = '0025',
}) => [
  'M',
  legs,
  name.padRight(20),
  'E',
  pnr.padRight(7),
  from,
  to,
  carrier.padRight(3),
  flight.padRight(5),
  julian,
  compartment,
  seat,
  sequence.padRight(5),
  '1',
  '00',
].join();
