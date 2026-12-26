import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/wizard/arrival_language.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fixtures.dart';
import '../../../helpers/test_app.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    container = ProviderContainer(overrides: testOverrides());
    addTearDown(container.dispose);
  });

  void landAt(String? code) =>
      container.read(tripsRepositoryProvider).saveTrips([makeTrip(change: (trip) => trip.copyWith(toAirportCode: code))]);

  test('is the language of the country the trip lands in, from the built-in airports at once', () {
    landAt(' nrt ');
    expect(container.read(arrivalLanguageProvider('trip-1')), Lang.ja);
  });

  test('looks other airports up, and is English until it knows', () async {
    landAt('VCP');
    final sub = container.listen(arrivalLanguageProvider('trip-1'), (_, _) {});
    addTearDown(sub.close);

    expect(sub.read(), Lang.en);
    await container.read(airportTableProvider.future);
    await pumpEventQueue();
    expect(sub.read(), Lang.pt);
  });

  test('is English without a destination', () {
    landAt(null);
    expect(container.read(arrivalLanguageProvider('trip-1')), Lang.en);
    expect(container.read(arrivalLanguageProvider('gone')), Lang.en);
  });
}
