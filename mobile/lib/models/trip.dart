import '../core/json.dart';

const _unset = Object();

enum TripDirection {
  outgoing,
  incoming;

  static TripDirection? fromJson(Object? value) => switch (value) {
    'outgoing' => outgoing,
    'incoming' => incoming,
    _ => null,
  };
}

class Trip {
  const Trip({
    required this.id,
    required this.name,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.direction,
    this.flightNumber,
    this.fromAirportCode,
    this.toAirportCode,
    this.departureAt,
    this.arrivalAt,
    this.estimatedDepartureAt,
    this.departureZone,
    this.arrivalZone,
    this.gate,
    this.terminal,
    this.outboundTripId,
    this.extra = const {},
  });

  factory Trip.fromJson(JsonMap json) => Trip(
    id: asString(json['id']) ?? '',
    name: asString(json['name']) ?? '',
    description: asString(json['description']),
    color: asString(json['color']) ?? luggageColors[2].hex,
    direction: TripDirection.fromJson(json['direction']),
    flightNumber: asString(json['flightNumber']),
    fromAirportCode: asString(json['fromAirportCode']),
    toAirportCode: asString(json['toAirportCode']),
    departureAt: asString(json['departureAt']),
    arrivalAt: asString(json['arrivalAt']),
    estimatedDepartureAt: asString(json['estimatedDepartureAt']),
    departureZone: asString(json['departureZone']),
    arrivalZone: asString(json['arrivalZone']),
    gate: asString(json['gate']),
    terminal: asString(json['terminal']),
    outboundTripId: asString(json['outboundTripId']),
    createdAt: asString(json['createdAt']) ?? '',
    updatedAt: asString(json['updatedAt']) ?? '',
    extra: unknownFields(json, _fields),
  );

  static const _fields = {
    'id',
    'name',
    'description',
    'color',
    'direction',
    'flightNumber',
    'fromAirportCode',
    'toAirportCode',
    'departureAt',
    'arrivalAt',
    'estimatedDepartureAt',
    'departureZone',
    'arrivalZone',
    'gate',
    'terminal',
    'outboundTripId',
    'createdAt',
    'updatedAt',
  };

  final String id;
  final String name;
  final String? description;

  /// A hex colour like `#7CC4FF`, one of [luggageColors] unless imported.
  final String color;
  final TripDirection? direction;
  final String? flightNumber;
  final String? fromAirportCode;
  final String? toAirportCode;

  /// ISO datetime, in UTC: the moment the flight leaves, which reads on
  /// the clocks of [departureZone].
  final String? departureAt;

  /// ISO datetime, in UTC, which reads on the clocks of [arrivalZone].
  final String? arrivalAt;

  /// ISO datetime: when the flight now leaves, once the traveller typed in
  /// a delay. [departureAt] stays the scheduled time. It leaves from the
  /// same airport, so it reads in [departureZone] too.
  final String? estimatedDepartureAt;

  /// The IANA time zone the flight leaves in, like `Asia/Tokyo`, so that
  /// its times read as the airport's clocks show them wherever the phone
  /// is. Trips from before trips kept zones have none, and read on the
  /// phone's clock, as they always did.
  final String? departureZone;

  /// The IANA time zone the flight lands in, as [departureZone] is for
  /// the departure.
  final String? arrivalZone;

  /// As the airport shows it, like `B32`. Typed in by the traveller: boarding passes don't carry it.
  final String? gate;

  /// As the airport shows it, like `2E`.
  final String? terminal;

  /// On a return trip: the outgoing trip the return check compares its bags with.
  final String? outboundTripId;
  final String createdAt;
  final String updatedAt;

  /// Fields a newer version of the app wrote, which this one doesn't know:
  /// written back as they are, so saving here doesn't drop them for a
  /// phone that restores this one's backup. Every field this version reads is in `_fields`.
  final JsonMap extra;

  JsonMap toJson() => compactJson({
    'id': id,
    'name': name,
    'description': description,
    'color': color,
    'direction': direction?.name,
    'flightNumber': flightNumber,
    'fromAirportCode': fromAirportCode,
    'toAirportCode': toAirportCode,
    'departureAt': departureAt,
    'arrivalAt': arrivalAt,
    'estimatedDepartureAt': estimatedDepartureAt,
    'departureZone': departureZone,
    'arrivalZone': arrivalZone,
    'gate': gate,
    'terminal': terminal,
    'outboundTripId': outboundTripId,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  })..addAll(extra);

  /// A copy with the given fields changed. Pass null to an optional field to clear it.
  Trip copyWith({
    String? id,
    String? name,
    Object? description = _unset,
    String? color,
    Object? direction = _unset,
    Object? flightNumber = _unset,
    Object? fromAirportCode = _unset,
    Object? toAirportCode = _unset,
    Object? departureAt = _unset,
    Object? arrivalAt = _unset,
    Object? estimatedDepartureAt = _unset,
    Object? departureZone = _unset,
    Object? arrivalZone = _unset,
    Object? gate = _unset,
    Object? terminal = _unset,
    Object? outboundTripId = _unset,
    String? createdAt,
    String? updatedAt,
  }) => Trip(
    id: id ?? this.id,
    name: name ?? this.name,
    description: identical(description, _unset) ? this.description : description as String?,
    color: color ?? this.color,
    direction: identical(direction, _unset) ? this.direction : direction as TripDirection?,
    flightNumber: identical(flightNumber, _unset) ? this.flightNumber : flightNumber as String?,
    fromAirportCode: identical(fromAirportCode, _unset) ? this.fromAirportCode : fromAirportCode as String?,
    toAirportCode: identical(toAirportCode, _unset) ? this.toAirportCode : toAirportCode as String?,
    departureAt: identical(departureAt, _unset) ? this.departureAt : departureAt as String?,
    arrivalAt: identical(arrivalAt, _unset) ? this.arrivalAt : arrivalAt as String?,
    estimatedDepartureAt: identical(estimatedDepartureAt, _unset) ? this.estimatedDepartureAt : estimatedDepartureAt as String?,
    departureZone: identical(departureZone, _unset) ? this.departureZone : departureZone as String?,
    arrivalZone: identical(arrivalZone, _unset) ? this.arrivalZone : arrivalZone as String?,
    gate: identical(gate, _unset) ? this.gate : gate as String?,
    terminal: identical(terminal, _unset) ? this.terminal : terminal as String?,
    outboundTripId: identical(outboundTripId, _unset) ? this.outboundTripId : outboundTripId as String?,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    extra: extra,
  );
}

/// A colour a trip or bag can be painted with.
class HueOption {
  const HueOption(this.label, this.hex);

  final String label;

  /// `#RRGGBB`, as stored in the records.
  final String hex;
}

/// Index 0 is the default bag colour, index 2 the default trip colour.
const luggageColors = [
  HueOption('Sand', '#E8C77E'),
  HueOption('Sky', '#7CC4FF'),
  HueOption('Coral', '#FF8A73'),
  HueOption('Mint', '#7FE3B5'),
  HueOption('Lilac', '#B9A6FF'),
  HueOption('Rose', '#F49AC1'),
  HueOption('Amber', '#FFB547'),
  HueOption('Slate', '#9AA4B2'),
];
