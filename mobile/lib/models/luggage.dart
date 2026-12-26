import '../core/json.dart';
import 'product.dart';
import 'trip.dart';

const _unset = Object();

/// Whether a bag goes in the hold or in the cabin.
enum LuggageKind {
  checked,
  cabin;

  static LuggageKind? fromJson(Object? value) => switch (value) {
    'checked' => checked,
    'cabin' => cabin,
    _ => null,
  };
}

/// A bag, and what is packed in it.
class Luggage {
  const Luggage({
    required this.id,
    required this.tripId,
    required this.name,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.products = const [],
    this.description,
    this.baggageTag,
    this.boardingPass,
    this.kind,
    this.emptyWeightKg,
    this.allowanceKg,
    this.extra = const {},
  });

  factory Luggage.fromJson(JsonMap json) => Luggage(
    id: asString(json['id']) ?? '',
    tripId: asString(json['tripId']) ?? '',
    name: asString(json['name']) ?? '',
    description: asString(json['description']),
    color: asString(json['color']) ?? luggageColors[0].hex,
    createdAt: asString(json['createdAt']) ?? '',
    updatedAt: asString(json['updatedAt']) ?? '',
    products: [
      for (final entry in asList(json['products']))
        if (asMap(entry) case final product?) Product.fromJson(product),
    ],
    baggageTag: asString(json['baggageTag']),
    boardingPass: asString(json['boardingPass']),
    kind: LuggageKind.fromJson(json['kind']),
    emptyWeightKg: asDouble(json['emptyWeightKg']),
    allowanceKg: asDouble(json['allowanceKg']),
    extra: unknownFields(json, _fields),
  );

  static const _fields = {
    'id',
    'tripId',
    'name',
    'description',
    'color',
    'createdAt',
    'updatedAt',
    'products',
    'baggageTag',
    'boardingPass',
    'kind',
    'emptyWeightKg',
    'allowanceKg',
  };

  final String id;
  final String tripId;
  final String name;
  final String? description;

  /// A hex colour like `#E8C77E`.
  final String color;
  final String createdAt;
  final String updatedAt;
  final List<Product> products;

  /// IATA 10-digit baggage tag number (digits only).
  final String? baggageTag;

  /// Raw IATA BCBP barcode string.
  final String? boardingPass;

  /// Hold or cabin; unset until the traveller says.
  final LuggageKind? kind;

  /// Weight of the empty bag in kilograms.
  final double? emptyWeightKg;

  /// The traveller's own weight limit for this bag in kilograms, from their ticket.
  final double? allowanceKg;

  /// Fields a newer version of the app wrote, which this one doesn't know:
  /// written back as they are, so saving here doesn't drop them for a
  /// phone that restores this one's backup. Every field this version reads is in `_fields`.
  final JsonMap extra;

  /// Every unit packed, counting quantities.
  int get itemCount => products.fold(0, (sum, product) => sum + product.quantity);

  JsonMap toJson() => compactJson({
    'id': id,
    'tripId': tripId,
    'name': name,
    'description': description,
    'color': color,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'products': [for (final product in products) product.toJson()],
    'baggageTag': baggageTag,
    'boardingPass': boardingPass,
    'kind': kind?.name,
    'emptyWeightKg': jsNumber(emptyWeightKg),
    'allowanceKg': jsNumber(allowanceKg),
  })..addAll(extra);

  /// A copy with the given fields changed. Pass null to an optional field to clear it.
  Luggage copyWith({
    String? id,
    String? tripId,
    String? name,
    Object? description = _unset,
    String? color,
    String? createdAt,
    String? updatedAt,
    List<Product>? products,
    Object? baggageTag = _unset,
    Object? boardingPass = _unset,
    Object? kind = _unset,
    Object? emptyWeightKg = _unset,
    Object? allowanceKg = _unset,
  }) => Luggage(
    id: id ?? this.id,
    tripId: tripId ?? this.tripId,
    name: name ?? this.name,
    description: identical(description, _unset) ? this.description : description as String?,
    color: color ?? this.color,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    products: products ?? this.products,
    baggageTag: identical(baggageTag, _unset) ? this.baggageTag : baggageTag as String?,
    boardingPass: identical(boardingPass, _unset) ? this.boardingPass : boardingPass as String?,
    kind: identical(kind, _unset) ? this.kind : kind as LuggageKind?,
    emptyWeightKg: identical(emptyWeightKg, _unset) ? this.emptyWeightKg : (emptyWeightKg as num?)?.toDouble(),
    allowanceKg: identical(allowanceKg, _unset) ? this.allowanceKg : (allowanceKg as num?)?.toDouble(),
    extra: extra,
  );
}
