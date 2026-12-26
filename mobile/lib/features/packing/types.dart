/// Packing lists: what to pack for a trip, ticked off by hand or found in
/// the trip's bags. The `packing_lists` and `packing_templates` records, as
/// `types.ts` defines them.
library;

import 'package:collection/collection.dart';

import '../../core/json.dart';

/// Sections of a packing list, in the order they are shown.
enum PackingCategory {
  documents('Documents & money'),
  clothing('Clothes'),
  toiletries('Toiletries'),
  health('Health'),
  electronics('Tech'),
  gear('Gear'),
  kids('Kids'),
  other('Other');

  const PackingCategory(this.label);

  /// The section's heading.
  final String label;

  static PackingCategory? fromJson(Object? value) => values.firstWhereOrNull((category) => category.name == value);
}

/// The sections, in the order they are shown.
const packingCategories = PackingCategory.values;

bool isPackingCategory(Object? value) => PackingCategory.fromJson(value) != null;

/// Something to pack, before it is on a list.
class NewPackingItem {
  const NewPackingItem({required this.name, required this.quantity, required this.category, this.reason});

  factory NewPackingItem.fromJson(JsonMap json) => NewPackingItem(
    name: asString(json['name']) ?? '',
    quantity: asNum(json['quantity'])?.round() ?? 1,
    category: PackingCategory.fromJson(json['category']) ?? PackingCategory.other,
    reason: asString(json['reason']),
  );

  final String name;
  final int quantity;
  final PackingCategory category;

  /// Why it was suggested, when that isn't obvious.
  final String? reason;

  JsonMap toJson() => compactJson({'name': name, 'quantity': quantity, 'category': category.name, 'reason': reason});

  @override
  bool operator ==(Object other) =>
      other is NewPackingItem &&
      other.runtimeType == runtimeType &&
      other.name == name &&
      other.quantity == quantity &&
      other.category == category &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(name, quantity, category, reason);

  @override
  String toString() => 'NewPackingItem($name × $quantity, ${category.name}${reason == null ? '' : ', $reason'})';
}

const _unset = Object();

class PackingItem extends NewPackingItem {
  const PackingItem({required this.id, required super.name, required super.quantity, required super.category, super.reason, this.ticked});

  factory PackingItem.fromJson(JsonMap json) {
    final item = NewPackingItem.fromJson(json);
    return PackingItem(
      id: asString(json['id']) ?? '',
      name: item.name,
      quantity: item.quantity,
      category: item.category,
      reason: item.reason,
      ticked: asBool(json['ticked']),
    );
  }

  final String id;

  /// Ticked off by hand. An item is also packed once the trip's bags hold it.
  final bool? ticked;

  @override
  JsonMap toJson() => compactJson({...super.toJson(), 'id': id, 'ticked': ticked});

  /// A copy with the given fields changed. Pass null to [reason] or [ticked] to clear it.
  PackingItem copyWith({String? name, int? quantity, PackingCategory? category, Object? reason = _unset, Object? ticked = _unset}) =>
      PackingItem(
        id: id,
        name: name ?? this.name,
        quantity: quantity ?? this.quantity,
        category: category ?? this.category,
        reason: identical(reason, _unset) ? this.reason : reason as String?,
        ticked: identical(ticked, _unset) ? this.ticked : ticked as bool?,
      );

  @override
  bool operator ==(Object other) => other is PackingItem && super == other && other.id == id && other.ticked == ticked;

  @override
  int get hashCode => Object.hash(super.hashCode, id, ticked);
}

class PackingList {
  const PackingList({required this.items, required this.updatedAt});

  factory PackingList.fromJson(JsonMap json) => PackingList(
    items: [
      for (final entry in asList(json['items']))
        if (asMap(entry) case final item?) PackingItem.fromJson(item),
    ],
    updatedAt: asString(json['updatedAt']) ?? '',
  );

  final List<PackingItem> items;
  final String updatedAt;

  JsonMap toJson() => {
    'items': [for (final item in items) item.toJson()],
    'updatedAt': updatedAt,
  };
}

class PackingTemplate {
  const PackingTemplate({required this.id, required this.name, required this.items});

  factory PackingTemplate.fromJson(JsonMap json) => PackingTemplate(
    id: asString(json['id']) ?? '',
    name: asString(json['name']) ?? '',
    items: [
      for (final entry in asList(json['items']))
        if (asMap(entry) case final item?) NewPackingItem.fromJson(item),
    ],
  );

  final String id;
  final String name;
  final List<NewPackingItem> items;

  JsonMap toJson() => {
    'id': id,
    'name': name,
    'items': [for (final item in items) item.toJson()],
  };
}
