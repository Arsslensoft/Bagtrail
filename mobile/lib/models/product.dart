import '../core/json.dart';

/// Items added by photo or by name have no barcode. They get an item code
/// in its place, so adding the same item again still counts one more.
const itemCodePrefix = 'item:';

String itemCode(String name) => '$itemCodePrefix${name.trim().toLowerCase()}';

const _unset = Object();

/// One kind of item packed in a bag, and how many of it.
class Product {
  const Product({
    required this.id,
    required this.barcode,
    required this.name,
    required this.quantity,
    required this.addedAt,
    this.updatedAt,
    this.brand,
    this.description,
    this.imageUrl,
    this.resolved,
    this.value,
    this.currency,
    this.purchasedAt,
    this.boughtOnTrip,
    this.weightGrams,
    this.volumeMl,
    this.netContent,
    this.photoId,
    this.extra = const {},
  });

  factory Product.fromJson(JsonMap json) => Product(
    id: asString(json['id']) ?? '',
    barcode: asString(json['barcode']) ?? '',
    name: asString(json['name']) ?? 'Unknown item',
    brand: asString(json['brand']),
    description: asString(json['description']),
    imageUrl: asString(json['imageUrl']),
    resolved: asBool(json['resolved']),
    quantity: asInt(json['quantity']) ?? 1,
    addedAt: asString(json['addedAt']) ?? '',
    updatedAt: asString(json['updatedAt']),
    value: asDouble(json['value']),
    currency: asString(json['currency']),
    purchasedAt: asString(json['purchasedAt']),
    boughtOnTrip: asBool(json['boughtOnTrip']),
    weightGrams: asDouble(json['weightGrams']),
    volumeMl: asDouble(json['volumeMl']),
    netContent: asString(json['netContent']),
    photoId: asString(json['photoId']),
    extra: unknownFields(json, _fields),
  );

  static const _fields = {
    'id',
    'barcode',
    'name',
    'brand',
    'description',
    'imageUrl',
    'resolved',
    'quantity',
    'addedAt',
    'updatedAt',
    'value',
    'currency',
    'purchasedAt',
    'boughtOnTrip',
    'weightGrams',
    'volumeMl',
    'netContent',
    'photoId',
  };

  final String id;

  /// The product's barcode, or an item code (see [itemCode]) for items without one.
  final String barcode;
  final String name;
  final String? brand;
  final String? description;
  final String? imageUrl;

  /// Whether a product database knew the barcode.
  final bool? resolved;
  final int quantity;
  final String addedAt;

  /// When it last changed, as ISO 8601; null for items saved before it was kept.
  final String? updatedAt;

  /// Price of one unit, in [currency].
  final double? value;

  /// ISO 4217 code of [value], e.g. "EUR".
  final String? currency;

  /// When it was bought, as an ISO date (YYYY-MM-DD).
  final String? purchasedAt;

  /// Bought abroad on this trip. Only those count towards duty-free goods limits.
  final bool? boughtOnTrip;

  /// Weight of one unit in grams, as the traveller entered it.
  final double? weightGrams;

  /// Volume of one unit in millilitres, for liquids, as the traveller entered it.
  final double? volumeMl;

  /// Pack size printed on the product, as the product database gives it, e.g. "250 ml" or "1.5 kg".
  final String? netContent;

  /// Photo of the item or its receipt, kept in the item photo store under this id.
  final String? photoId;

  /// Fields a newer version of the app wrote, which this one doesn't know:
  /// written back as they are, so saving here doesn't drop them for a
  /// phone that restores this one's backup. Every field this version reads is in `_fields`.
  final JsonMap extra;

  bool get hasBarcode => !barcode.startsWith(itemCodePrefix);

  JsonMap toJson() => compactJson({
    'id': id,
    'barcode': barcode,
    'name': name,
    'brand': brand,
    'description': description,
    'imageUrl': imageUrl,
    'resolved': resolved,
    'quantity': quantity,
    'addedAt': addedAt,
    'updatedAt': updatedAt,
    'value': jsNumber(value),
    'currency': currency,
    'purchasedAt': purchasedAt,
    'boughtOnTrip': boughtOnTrip,
    'weightGrams': jsNumber(weightGrams),
    'volumeMl': jsNumber(volumeMl),
    'netContent': netContent,
    'photoId': photoId,
  })..addAll(extra);

  /// A copy with the given fields changed. Pass null to an optional field to clear it.
  Product copyWith({
    String? id,
    String? barcode,
    String? name,
    Object? brand = _unset,
    Object? description = _unset,
    Object? imageUrl = _unset,
    Object? resolved = _unset,
    int? quantity,
    String? addedAt,
    String? updatedAt,
    Object? value = _unset,
    Object? currency = _unset,
    Object? purchasedAt = _unset,
    Object? boughtOnTrip = _unset,
    Object? weightGrams = _unset,
    Object? volumeMl = _unset,
    Object? netContent = _unset,
    Object? photoId = _unset,
  }) => Product(
    id: id ?? this.id,
    barcode: barcode ?? this.barcode,
    name: name ?? this.name,
    brand: identical(brand, _unset) ? this.brand : brand as String?,
    description: identical(description, _unset) ? this.description : description as String?,
    imageUrl: identical(imageUrl, _unset) ? this.imageUrl : imageUrl as String?,
    resolved: identical(resolved, _unset) ? this.resolved : resolved as bool?,
    quantity: quantity ?? this.quantity,
    addedAt: addedAt ?? this.addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    value: identical(value, _unset) ? this.value : (value as num?)?.toDouble(),
    currency: identical(currency, _unset) ? this.currency : currency as String?,
    purchasedAt: identical(purchasedAt, _unset) ? this.purchasedAt : purchasedAt as String?,
    boughtOnTrip: identical(boughtOnTrip, _unset) ? this.boughtOnTrip : boughtOnTrip as bool?,
    weightGrams: identical(weightGrams, _unset) ? this.weightGrams : (weightGrams as num?)?.toDouble(),
    volumeMl: identical(volumeMl, _unset) ? this.volumeMl : (volumeMl as num?)?.toDouble(),
    netContent: identical(netContent, _unset) ? this.netContent : netContent as String?,
    photoId: identical(photoId, _unset) ? this.photoId : photoId as String?,
    extra: extra,
  );
}
