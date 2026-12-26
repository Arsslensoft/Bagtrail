import Foundation

/// The App Group Runner and this extension share; `boardAppGroup` in
/// `board_sync.dart`.
let boardAppGroup = "group.com.arsslensoft.bagtrail"

/// Where the app keeps the snapshot in the group's `UserDefaults`; `boardDataKey`.
let boardDataKey = "departure_board"

/// Where the flight stands, as `BoardState` in `board.dart`.
enum BoardState: String, Codable {
  case upcoming, today, boarding, inFlight, landed
}

/// The leads `board.dart` uses, so the timeline moves on as the app would.
enum BoardLeads {
  static let today: TimeInterval = 24 * 3600
  static let boarding: TimeInterval = 3 * 3600
  static let landedHold: TimeInterval = 2 * 3600
}

/// The next flight, as the app wrote it (`BoardSnapshot.toJson`). Times are
/// milliseconds since the epoch, told on the clocks of `departureZone` and
/// `arrivalZone`. The flights after it, under `next`, are read by
/// `decodeAll`.
struct BoardSnapshot: Codable, Hashable {
  var v: Int
  var state: BoardState
  var isPrivate: Bool
  var departure: Int64
  var scheduledDeparture: Int64?
  var arrival: Int64?
  var url: String?
  var tripId: String?
  var name: String?
  var flight: String?
  var from: String?
  var to: String?
  var fromCity: String?
  var toCity: String?
  var gate: String?
  var terminal: String?
  var seat: String?
  var bags: Int?
  var bagsPacked: Int?

  /// The IANA zones the trip keeps for the departure, delay and all, and
  /// the arrival, like `Asia/Tokyo`. Missing for a trip that keeps none,
  /// from an app before trips kept zones, and on a private board.
  var departureZone: String?
  var arrivalZone: String?

  enum CodingKeys: String, CodingKey {
    case v, state, departure, scheduledDeparture, arrival, url, tripId, name, flight, from, to
    case fromCity, toCity, gate, terminal, seat, bags, bagsPacked, departureZone, arrivalZone
    case isPrivate = "private"
  }

  var departureDate: Date { Date(milliseconds: departure) }
  var scheduledDate: Date? { scheduledDeparture.map(Date.init(milliseconds:)) }
  var arrivalDate: Date? { arrival.map(Date.init(milliseconds:)) }
  var link: URL? { url.flatMap(URL.init(string:)) }

  /// Delayed: the scheduled time is kept only when a delay moved it.
  var isDelayed: Bool { scheduledDeparture != nil }

  /// The clocks the departure, delay and all, reads on: the trip's zone,
  /// or the phone's for a trip that keeps none (or one this phone doesn't
  /// know), as before trips kept zones.
  var departureTimeZone: TimeZone { departureZone.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent }

  /// The clocks the arrival reads on, as `departureTimeZone` for the departure.
  var arrivalTimeZone: TimeZone { arrivalZone.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent }

  /// `T2E · Gate K32`, or nil before either is known.
  var gateLine: String? {
    let parts = [terminal.map { "T\($0)" }, gate.map { "Gate \($0)" }].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// Where the flight stands at [date], or nil once it has left the board:
  /// `boardState` in `board.dart`.
  func state(at date: Date) -> BoardState? {
    let departure = departureDate
    if departure > date {
      let left = departure.timeIntervalSince(date)
      if left <= BoardLeads.boarding { return .boarding }
      if left <= BoardLeads.today { return .today }
      return .upcoming
    }
    guard let arrival = arrivalDate, arrival > departure else { return nil }
    if arrival > date { return .inFlight }
    return date.timeIntervalSince(arrival) < BoardLeads.landedHold ? .landed : nil
  }

  /// The moments after [date] when the state changes, for the timeline.
  func changes(after date: Date) -> [Date] {
    let departure = departureDate
    var moments = [
      departure.addingTimeInterval(-BoardLeads.today),
      departure.addingTimeInterval(-BoardLeads.boarding),
      departure,
    ]
    if let arrival = arrivalDate, arrival > departure {
      moments += [arrival, arrival.addingTimeInterval(BoardLeads.landedHold)]
    }
    return moments.filter { $0 > date }
  }

  /// Every flight the app last wrote: the board's own first, then the
  /// flights after it, or none when there is no flight ahead.
  static func loadAll(from defaults: UserDefaults? = UserDefaults(suiteName: boardAppGroup)) -> [BoardSnapshot] {
    guard let text = defaults?.string(forKey: boardDataKey), let data = text.data(using: .utf8) else { return [] }
    return decodeAll(data)
  }

  /// The board's flight in [data], then the ones under `next`. Those are
  /// read apart, so that `BoardSnapshot`, the Live Activity's state too,
  /// stays one flight.
  static func decodeAll(_ data: Data) -> [BoardSnapshot] {
    guard let first = try? JSONDecoder().decode(BoardSnapshot.self, from: data) else { return [] }
    return [first] + ((try? JSONDecoder().decode(NextFlights.self, from: data))?.next ?? [])
  }

  /// A flight for previews and the widget gallery.
  static let sample = BoardSnapshot(
    v: 1, state: .today, isPrivate: false,
    departure: Date().addingTimeInterval(5 * 3600 + 42 * 60).milliseconds,
    scheduledDeparture: nil, arrival: Date().addingTimeInterval(8 * 3600).milliseconds,
    url: nil, tripId: nil, name: "Paris", flight: "TU724", from: "TUN", to: "CDG",
    fromCity: "Tunis", toCity: "Paris", gate: "K32", terminal: "2E", seat: "14C", bags: 2, bagsPacked: 1)
}

/// The flights after the board's own, as `BoardSnapshot.next` in `board.dart` writes them.
private struct NextFlights: Decodable {
  var next: [BoardSnapshot]?
}

/// The flight the board shows at [date] among [flights], as `boardSnapshot`
/// in `board.dart` picks it: the one in the air, else the next one boarding,
/// else one that just landed, else the next to depart. Nil when none is on
/// the board then.
func boardFlight(_ flights: [BoardSnapshot], at date: Date) -> BoardSnapshot? {
  let onBoard = flights.compactMap { flight in flight.state(at: date).map { (flight: flight, state: $0) } }
    .sorted { $0.flight.departure < $1.flight.departure }
  let chosen =
    onBoard.first(where: { $0.state == .inFlight }) ?? onBoard.first(where: { $0.state == .boarding })
    ?? onBoard.first(where: { $0.state == .landed }) ?? onBoard.first
  return chosen?.flight
}

extension Date {
  init(milliseconds: Int64) { self.init(timeIntervalSince1970: TimeInterval(milliseconds) / 1000) }
  var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}

extension Date.FormatStyle {
  /// This style on the clocks of [zone].
  func on(_ zone: TimeZone) -> Date.FormatStyle {
    var style = self
    style.timeZone = zone
    return style
  }
}

/// `UTC+9` when the clocks of [zone] read [date] differently from the
/// phone's, as `flightZoneHint` in `trip_time.dart` writes it; nil when
/// they read the same.
func zoneHint(_ zone: TimeZone, at date: Date, phone: TimeZone = .current) -> String? {
  let seconds = zone.secondsFromGMT(for: date)
  guard seconds != phone.secondsFromGMT(for: date) else { return nil }
  let minutes = abs(seconds) / 60
  guard minutes > 0 else { return "UTC" }
  let rest = minutes % 60 == 0 ? "" : String(format: ":%02d", minutes % 60)
  return "UTC\(seconds < 0 ? "-" : "+")\(minutes / 60)\(rest)"
}

/// [date]'s time of day on the clocks of [zone], in the phone's locale,
/// with the zone where the phone's clock reads differently: `10:30 UTC+9`.
func clockText(_ date: Date, in zone: TimeZone) -> String {
  let clock = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).on(zone))
  return [clock, zoneHint(zone, at: date)].compactMap { $0 }.joined(separator: " ")
}
