import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../models/trip.dart';
import '../../utils/money.dart';
import '../../utils/trip_time.dart';
import 'types.dart';

/// The most an airline has to pay for a passenger's checked baggage under the
/// Montreal Convention, unless they declared a higher value at check-in: 1,519
/// Special Drawing Rights since 28 December 2024.
const montrealLimitSdr = 1519;

const statusLabels = {ClaimStatus.delayed: 'Delayed', ClaimStatus.lost: 'Lost', ClaimStatus.damaged: 'Damaged'};

/// `2026-10-13` plus 21 days → `2026-11-03`.
String addDays(String isoDate, int days) {
  final date = DateTime.parse('${isoDate.substring(0, isoDate.length < 10 ? isoDate.length : 10)}T00:00:00Z');
  return isoString(date.add(Duration(days: days))).substring(0, 10);
}

/// The local calendar date of [time], as YYYY-MM-DD.
String localDate(DateTime time) => isoDate(time.toLocal());

class Valuation {
  const Valuation({required this.totals, required this.valued, required this.unvalued});

  /// Value of the items that have one, per currency.
  final List<({String currency, double amount})> totals;
  final List<Product> valued;
  final List<Product> unvalued;
}

Valuation valueItems(List<Product> products) {
  final valued = products.where((p) => p.value != null && (p.currency ?? '').isNotEmpty).toList();
  return Valuation(
    totals: totalsByCurrency([for (final p in valued) (amount: p.value! * p.quantity, currency: p.currency!)]),
    valued: valued,
    unvalued: products.where((p) => !valued.contains(p)).toList(),
  );
}

class Deadline {
  const Deadline({required this.title, required this.detail, required this.urgent, this.date});

  final String title;

  /// ISO date, when there is one.
  final String? date;
  final String detail;

  /// Past its date, or something to do straight away.
  final bool urgent;
}

/// What the traveller has to do by when, under the Montreal Convention
/// (articles 17, 31 and 35), which EU rules and most airlines follow.
/// [today] is a local date, YYYY-MM-DD; it defaults to today. The days
/// count from the day the flight landed, on the clock where it landed (or
/// left, without an arrival), or on the phone's ([phone]) for a trip that
/// keeps no zone.
List<Deadline> claimDeadlines(ClaimRecord record, Trip? trip, {String? today, String? phone}) {
  final status = record.status;
  if (status == null) return [];
  final now = today ?? localDate(DateTime.now());
  final deadlines = <Deadline>[];
  final arrivedOn =
      flightDate(trip?.arrivalAt, zone: trip?.arrivalZone, phone: phone) ??
      flightDate(trip?.departureAt, zone: trip?.departureZone, phone: phone) ??
      record.reportedOn;

  if ((record.fileReference ?? '').isEmpty) {
    deadlines.add(
      const Deadline(
        title: 'Report it to the airline',
        detail: 'At the baggage desk before you leave the airport, or online straight away. You get a Property Irregularity Report (PIR) with a file reference; add it here.',
        urgent: true,
      ),
    );
  }

  if (status == ClaimStatus.damaged) {
    final from = record.receivedOn ?? record.reportedOn ?? arrivedOn;
    if (from != null && from.isNotEmpty) {
      final date = addDays(from, 7);
      deadlines.add(
        Deadline(
          title: 'Complain in writing',
          date: date,
          detail: 'Within 7 days of getting the bag back. Keep the bag and the damaged items until the airline has seen them or says you need not.',
          urgent: date.compareTo(now) <= 0,
        ),
      );
    }
  }

  if (status == ClaimStatus.delayed) {
    final receivedOn = record.receivedOn;
    if (receivedOn != null && receivedOn.isNotEmpty) {
      final date = addDays(receivedOn, 21);
      deadlines.add(
        Deadline(
          title: 'Claim your costs',
          date: date,
          detail: 'Within 21 days of getting the bag back, with the receipts for what you had to buy.',
          urgent: date.compareTo(now) <= 0,
        ),
      );
    } else if (arrivedOn != null && arrivedOn.isNotEmpty) {
      final date = addDays(arrivedOn, 21);
      deadlines.add(
        Deadline(
          title: 'Claim it as lost if still missing',
          date: date,
          detail: 'A bag that has not turned up 21 days after the flight counts as lost. Keep the receipts for what you buy meanwhile.',
          urgent: date.compareTo(now) <= 0,
        ),
      );
    }
  }

  if (status == ClaimStatus.lost && arrivedOn != null && arrivedOn.isNotEmpty) {
    deadlines.add(
      Deadline(
        title: 'Claim for the bag and its contents',
        detail: 'Send the claim now, with the contents list and their values. Courts take claims for up to 2 years after the flight.',
        date: addDays(arrivedOn, 365 * 2),
        urgent: false,
      ),
    );
  }

  return deadlines;
}

class Readiness {
  const Readiness({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  bool operator ==(Object other) => other is Readiness && other.label == label && other.done == done;

  @override
  int get hashCode => Object.hash(label, done);

  @override
  String toString() => 'Readiness($label, $done)';
}

/// What makes the pack strong, so the traveller can fill gaps before anything goes wrong.
List<Readiness> claimReadiness(Luggage luggage, ClaimRecord record, {required bool hasTag}) {
  final valued = valueItems(luggage.products).valued;
  final withPhoto = luggage.products.where((p) => (p.photoId ?? '').isNotEmpty).length;
  final total = luggage.products.length;
  return [
    Readiness(
      label: total > 0 ? '${valued.length} of $total item${total == 1 ? '' : 's'} have a value' : 'List what is in the bag',
      done: total > 0 && valued.length == total,
    ),
    Readiness(
      label: total > 0 ? '$withPhoto of $total have a photo or receipt' : 'Photos of the items or receipts',
      done: total > 0 && withPhoto == total,
    ),
    Readiness(label: 'Photo of the packed bag', done: record.packedPhotoIds.isNotEmpty),
    Readiness(label: 'Bag tag number', done: hasTag),
    Readiness(label: 'Boarding pass', done: (luggage.boardingPass ?? '').isNotEmpty),
  ];
}
