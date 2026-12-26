/// Claim pack: what a traveller needs to claim for a delayed, lost or damaged
/// checked bag. Item values, purchase dates and photos live on the products
/// themselves; this record holds what belongs to the claim. The `claim_pack`
/// record, as `types.ts` defines it.
library;

import 'package:collection/collection.dart';

import '../../core/json.dart';

/// - `delayed`: the bag did not arrive with the flight.
/// - `lost`: still missing; airlines treat a bag as lost after 21 days.
/// - `damaged`: it arrived broken, or with items damaged or missing.
enum ClaimStatus {
  delayed,
  lost,
  damaged;

  static ClaimStatus? fromJson(Object? value) => values.firstWhereOrNull((status) => status.name == value);
}

enum ExpenseCategory {
  toiletries,
  clothing,
  transport,
  other;

  static ExpenseCategory? fromJson(Object? value) => values.firstWhereOrNull((category) => category.name == value);
}

const _unset = Object();

/// Something bought because the bag was not there.
class Expense {
  const Expense({
    required this.id,
    required this.date,
    required this.description,
    required this.category,
    required this.amount,
    required this.currency,
    this.receiptPhotoId,
  });

  factory Expense.fromJson(JsonMap json) => Expense(
    id: asString(json['id']) ?? '',
    date: asString(json['date']) ?? '',
    description: asString(json['description']) ?? '',
    category: ExpenseCategory.fromJson(json['category']) ?? ExpenseCategory.other,
    amount: asDouble(json['amount']) ?? 0,
    currency: asString(json['currency']) ?? '',
    receiptPhotoId: asString(json['receiptPhotoId']),
  );

  final String id;

  /// ISO date (YYYY-MM-DD).
  final String date;
  final String description;
  final ExpenseCategory category;
  final double amount;

  /// ISO 4217.
  final String currency;

  /// Photo of the receipt, in the claim photo store.
  final String? receiptPhotoId;

  JsonMap toJson() => compactJson({
    'id': id,
    'date': date,
    'description': description,
    'category': category.name,
    'amount': jsNumber(amount),
    'currency': currency,
    'receiptPhotoId': receiptPhotoId,
  });

  /// A copy with the given fields changed. Pass null to [receiptPhotoId] to clear it.
  Expense copyWith({
    String? id,
    String? date,
    String? description,
    ExpenseCategory? category,
    double? amount,
    String? currency,
    Object? receiptPhotoId = _unset,
  }) => Expense(
    id: id ?? this.id,
    date: date ?? this.date,
    description: description ?? this.description,
    category: category ?? this.category,
    amount: amount ?? this.amount,
    currency: currency ?? this.currency,
    receiptPhotoId: identical(receiptPhotoId, _unset) ? this.receiptPhotoId : receiptPhotoId as String?,
  );
}

class ClaimRecord {
  const ClaimRecord({
    required this.luggageId,
    required this.updatedAt,
    this.packedPhotoIds = const [],
    this.expenses = const [],
    this.status,
    this.fileReference,
    this.reportedOn,
    this.receivedOn,
    this.deliveryAddress,
    this.notes,
  });

  factory ClaimRecord.fromJson(JsonMap json) => ClaimRecord(
    luggageId: asString(json['luggageId']) ?? '',
    status: ClaimStatus.fromJson(json['status']),
    fileReference: asString(json['fileReference']),
    reportedOn: asString(json['reportedOn']),
    receivedOn: asString(json['receivedOn']),
    deliveryAddress: asString(json['deliveryAddress']),
    notes: asString(json['notes']),
    packedPhotoIds: [for (final id in asList(json['packedPhotoIds'])) ?asString(id)],
    expenses: [
      for (final entry in asList(json['expenses']))
        if (asMap(entry) case final expense?) Expense.fromJson(expense),
    ],
    updatedAt: asString(json['updatedAt']) ?? '',
  );

  final String luggageId;

  /// Unset while nothing has gone wrong: the pack is just kept ready.
  final ClaimStatus? status;

  /// The airline's file reference from the Property Irregularity Report, e.g. LHRBA12345.
  final String? fileReference;

  /// ISO date the problem was reported to the airline.
  final String? reportedOn;

  /// ISO date a delayed or damaged bag was handed back.
  final String? receivedOn;

  /// Where the airline should deliver the bag, or reach the traveller.
  final String? deliveryAddress;

  /// Damage, missing items, what the desk said.
  final String? notes;

  /// Photos of the packed bag, taken before the trip, in the claim photo store.
  final List<String> packedPhotoIds;
  final List<Expense> expenses;
  final String updatedAt;

  JsonMap toJson() => compactJson({
    'luggageId': luggageId,
    'status': status?.name,
    'fileReference': fileReference,
    'reportedOn': reportedOn,
    'receivedOn': receivedOn,
    'deliveryAddress': deliveryAddress,
    'notes': notes,
    'packedPhotoIds': packedPhotoIds,
    'expenses': [for (final expense in expenses) expense.toJson()],
    'updatedAt': updatedAt,
  });

  /// A copy with the given fields changed. Pass null to an optional field to clear it.
  ClaimRecord copyWith({
    Object? status = _unset,
    Object? fileReference = _unset,
    Object? reportedOn = _unset,
    Object? receivedOn = _unset,
    Object? deliveryAddress = _unset,
    Object? notes = _unset,
    List<String>? packedPhotoIds,
    List<Expense>? expenses,
    String? updatedAt,
  }) => ClaimRecord(
    luggageId: luggageId,
    status: identical(status, _unset) ? this.status : status as ClaimStatus?,
    fileReference: identical(fileReference, _unset) ? this.fileReference : fileReference as String?,
    reportedOn: identical(reportedOn, _unset) ? this.reportedOn : reportedOn as String?,
    receivedOn: identical(receivedOn, _unset) ? this.receivedOn : receivedOn as String?,
    deliveryAddress: identical(deliveryAddress, _unset) ? this.deliveryAddress : deliveryAddress as String?,
    notes: identical(notes, _unset) ? this.notes : notes as String?,
    packedPhotoIds: packedPhotoIds ?? this.packedPhotoIds,
    expenses: expenses ?? this.expenses,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
