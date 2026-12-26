import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/allowance/allowance.dart';
import 'package:bagtrail/features/allowance/bag_allowance.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

void main() {
  late ProviderContainer container;
  late TripsRepository repository;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(AppStorage.memory()),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 15, 8)),
      ],
    );
    addTearDown(container.dispose);
    repository = container.read(tripsRepositoryProvider)
      ..saveTrips([makeTrip(change: (t) => t.copyWith(flightNumber: 'LH714'))])
      ..saveLuggages([
        makeLuggage(
          products: [makeProduct(name: 'Laptop', change: (p) => p.copyWith(weightGrams: 9000))],
        ),
      ]);
  });

  test('is null for a bag that does not exist', () => expect(container.read(bagAllowanceProvider('missing')), isNull));

  test('follows the bag as its kind, empty weight and limit change', () {
    final subscription = container.listen(bagAllowanceProvider('bag-1'), (_, _) {});
    expect(subscription.read()!.allowance.limitKg, isNull);

    repository.setBagKind('bag-1', LuggageKind.cabin);
    expect([subscription.read()!.allowance.limitKg, subscription.read()!.allowance.airlineName], [8, 'Lufthansa']);
    expect(subscription.read()!.over, isTrue);

    repository
      ..setEmptyWeightKg('bag-1', 1)
      ..setAllowanceKg('bag-1', 12);
    final check = subscription.read()!;
    expect([check.weight.totalKg, check.allowance.limitKg, check.allowance.source, check.over], [10, 12, AllowanceSource.yours, false]);

    repository.setAllowanceKg('bag-1', null);
    expect(subscription.read()!.allowance.source, AllowanceSource.airline);
  });
}
