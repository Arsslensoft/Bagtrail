/// The QR codes that carry a bag's items to another phone, which may have
/// another version of the app. So the JSON keeps its shape: the key order,
/// `null` for an empty column, and the 2900-byte limit per code.
library;

import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';

import '../../core/json.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';

/// One product in the code, written as the array
/// `[barcode, name, brand?, quantity, unresolved(1)?, description?]`.
class LuggageQRRow {
  const LuggageQRRow({
    required this.barcode,
    required this.name,
    required this.quantity,
    this.brand,
    this.unresolved = false,
    this.description,
  });

  /// The row for [product], without its picture. The description travels
  /// only for items whose barcode wasn't known, where it is all there is,
  /// and [withDescription] drops it to make a large item fit.
  factory LuggageQRRow.fromProduct(Product product, {bool withDescription = true}) {
    final unresolved = product.resolved == false;
    return LuggageQRRow(
      barcode: product.barcode,
      name: product.name,
      brand: product.brand,
      quantity: product.quantity,
      unresolved: unresolved,
      description: unresolved && withDescription ? product.description : null,
    );
  }

  /// A row as decoded JSON, or null when it isn't one.
  static LuggageQRRow? fromJson(Object? row) {
    if (row is! List || row.isEmpty) return null;
    Object? at(int index) => index < row.length ? row[index] : null;
    final barcode = asString(at(0));
    if (barcode == null) return null;
    final quantity = asInt(at(3));
    return LuggageQRRow(
      barcode: barcode,
      name: asString(at(1)) ?? barcode,
      brand: asString(at(2)),
      quantity: quantity != null && quantity > 0 ? quantity : 1,
      unresolved: at(4) == 1,
      description: asString(at(5)),
    );
  }

  final String barcode;
  final String name;
  final String? brand;
  final int quantity;

  /// The barcode wasn't in the product list.
  final bool unresolved;

  /// Sent only for unresolved items.
  final String? description;

  List<Object?> toJson() => [barcode, name, brand, quantity, unresolved ? 1 : null, description];

  /// The item to add to the bag. Its id and when it was added are left
  /// empty: `TripsRepository.addProduct` gives it both.
  Product toProduct() => Product(
    id: '',
    addedAt: '',
    barcode: barcode,
    name: name,
    brand: brand,
    quantity: quantity,
    resolved: !unresolved,
    description: unresolved ? (description ?? 'Barcode: $barcode') : null,
  );

  @override
  bool operator ==(Object other) => other is LuggageQRRow && const ListEquality<Object?>().equals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson());

  @override
  String toString() => 'LuggageQRRow(${toJson()})';
}

/// Compact shape encoded in the QR code.
class LuggageQRPayload {
  const LuggageQRPayload({required this.id, required this.name, required this.rows, this.sid, this.part, this.total});

  /// The bag's id on the phone that made the code.
  final String id;
  final String name;

  /// The products, written as `p`.
  final List<LuggageQRRow> rows;

  /// Multi-part fields — absent on single-part exports. All parts of one bag share [sid].
  final String? sid;

  /// 1 to [total].
  final int? part;
  final int? total;

  bool get isMultiPart => sid != null && part != null && total != null;

  JsonMap toJson() => {
    'app': 'lo',
    'v': 1,
    'id': id,
    'name': name,
    'p': [for (final row in rows) row.toJson()],
    'sid': ?sid,
    'part': ?part,
    'total': ?total,
  };
}

String encodeLuggagePayload(Luggage luggage) => jsonEncode(
  LuggageQRPayload(id: luggage.id, name: luggage.name, rows: [for (final p in luggage.products) LuggageQRRow.fromProduct(p)]).toJson(),
);

/// The bag in a scanned code, or null when the code holds something else:
/// a product barcode, a trip export, or a version this app can't read.
LuggageQRPayload? decodeLuggagePayload(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  final obj = asMap(decoded);
  if (obj == null || obj['app'] != 'lo' || obj['v'] != 1 || obj['p'] is! List) return null;
  return LuggageQRPayload(
    id: asString(obj['id']) ?? '',
    name: asString(obj['name']) ?? '',
    rows: [for (final row in asList(obj['p'])) ?LuggageQRRow.fromJson(row)],
    sid: asString(obj['sid']),
    part: asInt(obj['part']),
    total: asInt(obj['total']),
  );
}

/// The most a code holds, in UTF-8 bytes.
const qrMaxBytes = 2900;

int _byteLength(String s) => utf8.encode(s).length;

/// 12 random hex digits.
String _generateSessionId(Random random) => [for (var i = 0; i < 6; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

String _makePartPayload(Luggage luggage, List<LuggageQRRow> rows, String sid, int part, int total) =>
    jsonEncode(LuggageQRPayload(id: luggage.id, name: luggage.name, rows: rows, sid: sid, part: part, total: total).toJson());

/// The codes for the bag: one when everything fits, else numbered parts
/// that each fit. A product too large for a code on its own goes without
/// its description.
List<String> getQRPayloads(Luggage luggage, {Random? random}) {
  final single = encodeLuggagePayload(luggage);
  if (_byteLength(single) <= qrMaxBytes) return [single];

  final sid = _generateSessionId(random ?? Random.secure());
  final chunks = <List<LuggageQRRow>>[];
  var current = <LuggageQRRow>[];

  for (final pr in luggage.products) {
    final fullEntry = LuggageQRRow.fromProduct(pr);

    // Use total=99 as conservative worst-case for byte-length estimation
    bool fits(LuggageQRRow entry) => _byteLength(_makePartPayload(luggage, [...current, entry], sid, chunks.length + 1, 99)) <= qrMaxBytes;

    if (fits(fullEntry)) {
      current.add(fullEntry);
    } else {
      if (current.isNotEmpty) {
        chunks.add(current);
        current = [];
      }

      // Whole in a code of its own if it fits there, else without its description.
      current.add(fits(fullEntry) ? fullEntry : LuggageQRRow.fromProduct(pr, withDescription: false));
    }
  }
  if (current.isNotEmpty) chunks.add(current);

  final total = chunks.length;
  return [for (final (i, rows) in chunks.indexed) _makePartPayload(luggage, rows, sid, i + 1, total)];
}

// ---------------------------------------------------------------------------
// Reading a multi-part code
// ---------------------------------------------------------------------------

/// The parts of a multi-part code scanned so far.
class QRPartSession {
  const QRPartSession({required this.sid, required this.total, required this.luggageId, required this.luggageName, this.parts = const {}});

  final String sid;
  final int total;
  final String luggageId;
  final String luggageName;

  /// The rows of each part scanned, by part number.
  final Map<int, List<LuggageQRRow>> parts;

  int get collected => parts.length;

  bool get isComplete => collected >= total;

  /// [session] with [payload], a scanned part, added. A part of another
  /// bag's code starts a new session; a part scanned twice is ignored.
  static QRPartSession collect(QRPartSession? session, LuggageQRPayload payload) {
    final sid = payload.sid!;
    final base = session == null || session.sid != sid
        ? QRPartSession(sid: sid, total: payload.total!, luggageId: payload.id, luggageName: payload.name)
        : session;
    if (base.parts.containsKey(payload.part)) return base; // duplicate scan, ignore
    return QRPartSession(
      sid: base.sid,
      total: base.total,
      luggageId: base.luggageId,
      luggageName: base.luggageName,
      parts: {...base.parts, payload.part!: payload.rows},
    );
  }

  /// All the parts as one payload, their rows in part order.
  LuggageQRPayload assemble() =>
      LuggageQRPayload(id: luggageId, name: luggageName, rows: [for (var part = 1; part <= total; part++) ...?parts[part]]);
}
