/// Matching scanned claim stubs to bags.
library;

import 'package:collection/collection.dart';

import '../checks.dart';

/// Which bag a scanned stub belongs to: the bag that already has that
/// number, else the only bag still without one, else nobody (the traveller
/// picks). [known] says the bag already had the number.
({RecordedBag bag, bool known})? bagForStub(List<RecordedBag> bags, String digits) {
  final known = bags.firstWhereOrNull((b) => b.evidence.tagNumber == digits);
  if (known != null) return (bag: known, known: true);
  final missing = bags.where((b) => (b.evidence.tagNumber ?? '').isEmpty).toList();
  return missing.length == 1 ? (bag: missing.single, known: false) : null;
}
