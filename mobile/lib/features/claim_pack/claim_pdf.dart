import 'dart:typed_data';

import '../../core/json.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/boarding_pass.dart';
import '../../utils/money.dart';
import '../../utils/pdf.dart';
import '../../utils/trip_time.dart';
import 'claim.dart';
import 'types.dart';

const expenseLabels = {
  ExpenseCategory.toiletries: 'Toiletries',
  ExpenseCategory.clothing: 'Clothing',
  ExpenseCategory.transport: 'Transport',
  ExpenseCategory.other: 'Other',
};

/// What the tag guard record says about the bag, when it was recorded at check-in.
class ClaimCheckIn {
  const ClaimCheckIn({this.weightKg, this.marks, this.photos = const [], this.recordedAtHome = false});

  final double? weightKg;
  final String? marks;
  final List<PdfImage> photos;

  /// Whether the bag was recorded and sealed at home, with no photo from
  /// inside the airport: the normal case, which the claim says plainly.
  final bool recordedAtHome;
}

/// What the PDF says about the passenger from the boarding pass in the bag,
/// none of which the claim pack page shows otherwise; each null when the
/// pass has none.
typedef ClaimPassenger = ({String? name, String? bookingReference, String? seat});

/// The passenger's details from the boarding pass scanned into [luggage], or
/// null without one, so the page can say what the PDF holds before it is shared.
ClaimPassenger? claimPassenger(Luggage luggage) {
  final raw = luggage.boardingPass;
  final pass = raw != null && raw.isNotEmpty ? parseBoardingPass(raw) : null;
  if (pass == null) return null;
  String? orNull(String text) => text.trim().isEmpty ? null : text.trim();
  return (name: orNull('${pass.firstName} ${pass.lastName}'), bookingReference: orNull(pass.pnr), seat: orNull(pass.seat));
}

class ClaimPdfInput {
  const ClaimPdfInput({
    required this.luggage,
    required this.record,
    required this.photos,
    this.trip,
    this.tagNumber,
    this.checkIn,
    this.bookingReference = true,
    this.now,
    this.phone,
  });

  final Trip? trip;
  final Luggage luggage;
  final ClaimRecord record;

  /// The bag's tag number: from the bag, else from its tag guard record.
  final String? tagNumber;

  /// From the tag guard record, when the bag was recorded at check-in.
  final ClaimCheckIn? checkIn;

  /// JPEG bytes by photo id: item photos, packed-bag photos and receipts.
  final Map<String, Uint8List> photos;

  /// Whether the booking reference from the boarding pass goes in. Airlines
  /// generally ask for it, but the traveller may leave it out.
  final bool bookingReference;
  final DateTime? now;

  /// The phone's time zone, which the flight is dated in when the trip
  /// keeps no zone of its own.
  final String? phone;
}

/// `Blue suitcase` → `Baggage_claim_Blue_suitcase_2026-10-13.pdf`
String claimFileName(String bagName, {DateTime? now}) {
  final safe = bagName.replaceAll(RegExp('[^a-z0-9]+', caseSensitive: false), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return 'Baggage_claim_${safe.isNotEmpty ? '${safe}_' : ''}${localDate(now ?? DateTime.now())}.pdf';
}

String _money(double? amount, String? currency) =>
    amount != null && currency != null && currency.isNotEmpty ? formatMoney(amount, currency, locale: 'en_GB') : '';

/// Joins the parts that have text, as `[...].filter(Boolean).join(separator)` did.
String _join(Iterable<String?> parts, String separator) => parts.whereType<String>().where((p) => p.isNotEmpty).join(separator);

/// A claim-ready PDF: who, which flight, which bag, what was in it and what it was worth, and the costs since.
Future<Uint8List> buildClaimPdf(ClaimPdfInput input, PdfFonts fonts, {bool compress = true}) {
  final ClaimPdfInput(:trip, :luggage, :record, :tagNumber, :checkIn, :photos) = input;
  final now = input.now ?? DateTime.now();
  final doc = PdfDocument(
    fonts,
    footer: "Baggage claim · ${luggage.name} · prepared ${localDate(now)} from the passenger's own records",
    compress: compress,
  );
  final boardingPass = luggage.boardingPass;
  final pass = boardingPass != null && boardingPass.isNotEmpty ? parseBoardingPass(boardingPass) : null;
  final passenger = claimPassenger(luggage);
  final tag = tagNumber != null && tagNumber.isNotEmpty ? parseBaggageTag(tagNumber) : null;
  final status = record.status == null ? null : statusLabels[record.status];

  doc
    ..title('Baggage claim${status != null ? ': ${status.toLowerCase()} bag' : ''}')
    ..text(_join([luggage.name, trip?.name], ' · '), size: 11, grey: 0.35);

  final from = trip?.fromAirportCode;
  final to = trip?.toAirportCode;
  doc
    ..heading('Passenger and flight')
    ..fields([
      ('Passenger', passenger?.name),
      ('Booking reference', input.bookingReference ? passenger?.bookingReference : null),
      ('Flight', pass?.flight ?? trip?.flightNumber),
      (
        'Route',
        pass != null
            ? '${pass.fromAirport} – ${pass.toAirport}'
            : from != null && from.isNotEmpty && to != null && to.isNotEmpty
            ? '$from – $to'
            : null,
      ),
      // On the clock of the airport it left from, as the airline dates it.
      ('Date of flight', flightDate(trip?.departureAt, zone: trip?.departureZone, phone: input.phone) ?? pass?.dayLabel(now: now)),
      ('Seat', passenger?.seat),
    ]);

  final weightKg = checkIn?.weightKg;
  doc
    ..heading('The bag')
    ..fields([
      ('Bag tag number', tagNumber != null && tagNumber.isNotEmpty ? formatBaggageTag(tagNumber) : null),
      ('Tag issued by', tag?.airline != null ? '${tag!.airline!.name} (${tag.airline!.iata})' : null),
      ('Airline file reference', record.fileReference),
      ('Status', status),
      ('Reported to the airline', record.reportedOn),
      ('Bag handed back', record.receivedOn),
      ('Description', _join([luggage.name, luggage.description], ', ')),
      ('How to recognise it', checkIn?.marks),
      ('Weight at check-in', weightKg != null ? '${jsNumber(weightKg)} kg' : null),
      ('Deliver to / contact', record.deliveryAddress),
      ('Notes', record.notes),
    ]);
  final bagPhotos = [
    for (final id in record.packedPhotoIds)
      if (photos[id] case final jpeg?) PdfImage(jpeg: jpeg, caption: 'Packed, before the trip'),
    ...?checkIn?.photos,
  ];
  if (bagPhotos.isNotEmpty) {
    doc
      ..space(8)
      ..photos(bagPhotos);
  }
  if (checkIn != null && checkIn.recordedAtHome) {
    doc
      ..space(6)
      ..text(
        'No photos were taken inside the airport, and none are needed: the bag was recorded at home before the trip, and no photos are asked for where rules on photography differ. The tag number and weight at the desk were typed or scanned.',
        size: 9,
        grey: 0.35,
      );
  }

  final Valuation(:totals, :valued, :unvalued) = valueItems(luggage.products);
  doc.heading('Contents');
  if (luggage.products.isEmpty) {
    doc.text('No contents were listed for this bag.', grey: 0.35);
  } else {
    doc
      ..table(
        const [
          TableColumn('Item', 0.4),
          TableColumn('Qty', 0.07, align: ColumnAlign.right),
          TableColumn('Bought', 0.15),
          TableColumn('Each', 0.19, align: ColumnAlign.right),
          TableColumn('Total', 0.19, align: ColumnAlign.right),
        ],
        [
          for (final p in luggage.products)
            [
              _join([
                p.name,
                p.brand != null && p.brand!.isNotEmpty && !p.name.contains(p.brand!) ? '(${p.brand})' : null,
                // Items added by photo or by name show no barcode.
                p.hasBarcode && p.barcode != p.name ? '· ${p.barcode}' : null,
              ], ' '),
              '${p.quantity}',
              p.purchasedAt ?? '',
              _money(p.value, p.currency),
              p.value != null ? _money(p.value! * p.quantity, p.currency) : '',
            ],
        ],
      )
      ..space(6);
    for (final t in totals) {
      doc.text('Total ${t.currency}: ${formatMoney(t.amount, t.currency, locale: 'en_GB')}', bold: true);
    }
    if (unvalued.isNotEmpty) doc.text('${unvalued.length} of ${luggage.products.length} items have no value given.', grey: 0.35);
    if (valued.isNotEmpty && totals.length > 1) doc.text('Amounts are in the currencies they were paid in, not converted.', grey: 0.35);
  }

  if (record.expenses.isNotEmpty) {
    doc
      ..heading('Costs while the bag was missing')
      ..table(
        const [
          TableColumn('Date', 0.16),
          TableColumn('What', 0.48),
          TableColumn('Kind', 0.16),
          TableColumn('Amount', 0.2, align: ColumnAlign.right),
        ],
        [
          for (final e in record.expenses) [e.date, e.description, expenseLabels[e.category]!, _money(e.amount, e.currency)],
        ],
      )
      ..space(6);
    for (final t in totalsByCurrency([for (final e in record.expenses) (amount: e.amount, currency: e.currency)])) {
      doc.text('Total ${t.currency}: ${formatMoney(t.amount, t.currency, locale: 'en_GB')}', bold: true);
    }
  }

  final itemPhotos = [
    for (final p in luggage.products)
      if (p.photoId != null && photos[p.photoId] != null)
        PdfImage(jpeg: photos[p.photoId]!, caption: _join([p.name, _money(p.value, p.currency)], ' · ')),
  ];
  if (itemPhotos.isNotEmpty) {
    doc
      ..heading('Item photos and receipts')
      ..photos(itemPhotos, perRow: 4, maxHeight: 130);
  }

  final receipts = [
    for (final e in record.expenses)
      if (e.receiptPhotoId != null && photos[e.receiptPhotoId] != null)
        PdfImage(jpeg: photos[e.receiptPhotoId]!, caption: '${e.date} · ${e.description} · ${_money(e.amount, e.currency)}'),
  ];
  if (receipts.isNotEmpty) {
    doc
      ..heading('Receipts for costs')
      ..photos(receipts, maxHeight: 220);
  }

  return doc.toBytes();
}
