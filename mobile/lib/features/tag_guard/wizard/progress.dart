/// Where the check-in wizard picks up when it opens again.
library;

import '../models.dart';
import '../seal.dart';
import '../store.dart';

/// The seal made at home (`HOME_SEAL`), after the bags, their photos and details.
const homeSealStep = 3;

/// The desk (`DESK`): tag numbers and weights, with no camera needed.
const deskStep = 4;

/// The seal step (`SEAL`) at the desk.
const sealStep = 5;

/// The send step (`SEND`), after sealing.
const sendStep = 6;

/// Where to pick up: the first step with something left to do. Once the
/// bags are sealed at home, or the traveller has moved on to the desk, that
/// is the desk.
int startingStep(GuardRecord record, List<String> luggageIds) {
  final seal = currentSeal(record);
  if (seal != null) {
    if (isHomeSeal(seal)) return homeSealStep;
    return (seal.sharedAt ?? '').isNotEmpty ? sealStep : sendStep;
  }
  final picked = record.bags.where((b) => (b.checked ?? false) && luggageIds.contains(b.luggageId)).toList();
  if (picked.isEmpty) return 0;
  final atDesk = standingHomeSeal(record) != null || record.desk != null || picked.any((b) => (b.tagNumber ?? '').isNotEmpty);
  if (atDesk) return deskStep;
  if (picked.any((b) => !b.photos.any((p) => p.kind == PhotoKind.bag))) return 1;
  return homeSealStep;
}
