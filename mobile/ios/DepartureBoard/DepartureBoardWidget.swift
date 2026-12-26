import SwiftUI
import WidgetKit

/// The board at one moment: the snapshot, and where its flight stands then.
struct BoardEntry: TimelineEntry {
  let date: Date
  let snapshot: BoardSnapshot?

  var state: BoardState? { snapshot?.state(at: date) }

  /// Nothing to show: no flight ahead, or it has left the board.
  var isEmpty: Bool { state == nil }
}

/// One entry per change of state of each flight the app wrote (24 h before,
/// 3 h before, departure, arrival, and when a landed flight leaves the
/// board), each showing the flight the board picks then, so the next flight
/// takes over once one has left the board. The countdown is a timer text,
/// which ticks without reloads. The app reloads the widget whenever the
/// trips change.
struct BoardProvider: TimelineProvider {
  func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: Date(), snapshot: .sample) }

  func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
    let now = Date()
    let flights = BoardSnapshot.loadAll()
    let saved = boardFlight(flights, at: now) ?? flights.first
    completion(BoardEntry(date: now, snapshot: context.isPreview && saved == nil ? .sample : saved))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
    let now = Date()
    let flights = BoardSnapshot.loadAll()
    let moments = [now] + Set(flights.flatMap { $0.changes(after: now) }).sorted()
    let entries = moments.map { BoardEntry(date: $0, snapshot: boardFlight(flights, at: $0) ?? flights.first) }
    completion(Timeline(entries: entries, policy: .never))
  }
}

/// The departure board on the home screen and the lock screen.
struct DepartureBoardWidget: Widget {
  /// `boardIOSKind` in `board_sync.dart`.
  let kind = "DepartureBoard"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BoardProvider()) { entry in
      BoardView(entry: entry)
    }
    .configurationDisplayName("Departure board")
    .description("Your next flight, counting down to departure.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
  }
}

struct BoardView: View {
  let entry: BoardEntry

  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let c = BoardColors.of(scheme)
    content
      .widgetURL(entry.snapshot?.link)
      .boardBackground(family.isAccessory ? Color.clear : c.bg)
  }

  @ViewBuilder private var content: some View {
    switch family {
    case .accessoryInline: InlineBoard(entry: entry)
    case .accessoryCircular: CircularBoard(entry: entry)
    case .accessoryRectangular: RectangularBoard(entry: entry)
    case .systemMedium: MediumBoard(entry: entry)
    default: SmallBoard(entry: entry)
    }
  }
}

extension WidgetFamily {
  var isAccessory: Bool {
    switch self {
    case .accessoryInline, .accessoryCircular, .accessoryRectangular: return true
    default: return false
    }
  }
}

extension View {
  /// The widget's background: `containerBackground` from iOS 17, a plain background before.
  @ViewBuilder func boardBackground(_ color: Color) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(color, for: .widget)
    } else {
      background(color)
    }
  }
}

/// What the board says above the countdown, per state.
func headline(_ entry: BoardEntry) -> String {
  guard let snapshot = entry.snapshot, let state = entry.state else { return "No flight ahead" }
  switch state {
  case .upcoming: return snapshot.isPrivate ? "Your next flight" : "Next departure"
  case .today: return snapshot.isDelayed ? "Delayed · departs in" : "Departs in"
  case .boarding: return snapshot.isDelayed ? "Delayed · at the airport" : "Time for the airport"
  case .inFlight: return "In flight · lands in"
  case .landed: return "Landed"
  }
}

/// The countdown, or the date while the flight is days away, on the clocks
/// of the departure's zone. It ticks on its own.
struct Countdown: View {
  let entry: BoardEntry
  var size: CGFloat

  var body: some View {
    if let snapshot = entry.snapshot, let state = entry.state {
      switch state {
      case .upcoming:
        Text(snapshot.departureDate, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).on(snapshot.departureTimeZone))
          .font(.mono(size))
      case .today, .boarding:
        Text(snapshot.departureDate, style: .timer).font(.mono(size)).monospacedDigit()
      case .inFlight:
        Text(snapshot.arrivalDate ?? snapshot.departureDate, style: .timer).font(.mono(size)).monospacedDigit()
      case .landed:
        Text(snapshot.to ?? "Arrived").font(.mono(size))
      }
    } else {
      Text("— —").font(.mono(size))
    }
  }
}

struct SmallBoard: View {
  let entry: BoardEntry
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let c = BoardColors.of(scheme)
    let snapshot = entry.snapshot
    VStack(alignment: .leading, spacing: 6) {
      if let snapshot, !entry.isEmpty, !snapshot.isPrivate, let from = snapshot.from, let to = snapshot.to {
        HStack(spacing: 4) {
          FlapTiles(code: from, width: 15, height: 21, font: 12)
          Image(systemName: "airplane").font(.system(size: 9, weight: .semibold)).foregroundColor(c.text3)
          FlapTiles(code: to, width: 15, height: 21, font: 12)
        }
      } else {
        Image(systemName: "airplane.departure").font(.system(size: 18, weight: .semibold)).foregroundColor(c.accent)
      }
      Spacer(minLength: 0)
      Text(headline(entry)).font(.system(size: 12, weight: .semibold)).foregroundColor(c.text2).lineLimit(1)
      Countdown(entry: entry, size: 22).foregroundColor(c.accent).lineLimit(1).minimumScaleFactor(0.6)
      if let snapshot, !entry.isEmpty, !snapshot.isPrivate {
        Text([snapshot.flight, snapshot.gateLine].compactMap { $0 }.joined(separator: " · "))
          .font(.mono(11, semibold: false)).foregroundColor(c.text3).lineLimit(1)
      } else if entry.isEmpty {
        Text("Add a departure time to a trip").font(.system(size: 11)).foregroundColor(c.text3).lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}

struct MediumBoard: View {
  let entry: BoardEntry
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let c = BoardColors.of(scheme)
    if let snapshot = entry.snapshot, !entry.isEmpty, !snapshot.isPrivate {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text("DEPARTURE BOARD").font(.system(size: 10, weight: .bold)).kerning(1.2).foregroundColor(c.text3)
          Spacer()
          if let flight = snapshot.flight {
            Text(flight).font(.mono(12)).foregroundColor(c.text2)
          }
        }
        HStack(alignment: .top) {
          endpoint(snapshot.from, city: snapshot.fromCity, time: snapshot.departureDate, zone: snapshot.departureTimeZone, c: c)
          Spacer(minLength: 6)
          Image(systemName: "airplane").font(.system(size: 13, weight: .semibold)).foregroundColor(c.accent).padding(.top, 8)
          Spacer(minLength: 6)
          endpoint(snapshot.to, city: snapshot.toCity, time: snapshot.arrivalDate, zone: snapshot.arrivalTimeZone, c: c, trailing: true)
        }
        Spacer(minLength: 0)
        HStack(alignment: .lastTextBaseline) {
          VStack(alignment: .leading, spacing: 1) {
            Text(headline(entry)).font(.system(size: 11, weight: .semibold)).foregroundColor(c.text2)
            Countdown(entry: entry, size: 20).foregroundColor(c.accent).lineLimit(1)
          }
          Spacer()
          VStack(alignment: .trailing, spacing: 2) {
            if let gate = snapshot.gateLine {
              Text(gate).font(.mono(12)).foregroundColor(c.text)
            }
            Text(details(snapshot)).font(.system(size: 11)).foregroundColor(c.text3).lineLimit(1)
          }
        }
      }
    } else {
      SmallBoard(entry: entry)
    }
  }

  /// One end of the route, its time on the clocks of [zone], with the
  /// zone where the phone's clock reads differently.
  private func endpoint(_ code: String?, city: String?, time: Date?, zone: TimeZone, c: BoardColors, trailing: Bool = false) -> some View {
    VStack(alignment: trailing ? .trailing : .leading, spacing: 3) {
      FlapTiles(code: code ?? "···", width: 19, height: 26, font: 15)
      Text(city ?? " ").font(.system(size: 11)).foregroundColor(c.text2).lineLimit(1)
      if let time {
        Text(clockText(time, in: zone)).font(.mono(12, semibold: false)).foregroundColor(c.text).lineLimit(1).minimumScaleFactor(0.8)
      }
    }
  }

  private func details(_ snapshot: BoardSnapshot) -> String {
    var parts: [String] = []
    if let seat = snapshot.seat { parts.append("Seat \(seat)") }
    if let bags = snapshot.bags, bags > 0 { parts.append("\(snapshot.bagsPacked ?? 0)/\(bags) bags packed") }
    return parts.joined(separator: " · ")
  }
}

struct RectangularBoard: View {
  let entry: BoardEntry

  var body: some View {
    let snapshot = entry.snapshot
    VStack(alignment: .leading, spacing: 1) {
      if let snapshot, !entry.isEmpty, !snapshot.isPrivate, let from = snapshot.from, let to = snapshot.to {
        Text("\(from) → \(to)").font(.mono(14)).widgetAccentable()
      } else {
        Label("Flight", systemImage: "airplane").font(.headline).widgetAccentable()
      }
      Text(headline(entry)).font(.caption).lineLimit(1)
      Countdown(entry: entry, size: 15).lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct CircularBoard: View {
  let entry: BoardEntry

  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      VStack(spacing: 0) {
        Image(systemName: entry.state == .inFlight ? "airplane" : "airplane.departure").font(.system(size: 12, weight: .semibold))
        if let snapshot = entry.snapshot, entry.state == .today || entry.state == .boarding {
          Text(snapshot.departureDate, style: .timer).font(.mono(10)).multilineTextAlignment(.center).minimumScaleFactor(0.5)
        } else if let snapshot = entry.snapshot, !snapshot.isPrivate, let to = snapshot.to, !entry.isEmpty {
          Text(to).font(.mono(11))
        }
      }
      .padding(4)
    }
  }
}

struct InlineBoard: View {
  let entry: BoardEntry

  var body: some View {
    if let snapshot = entry.snapshot, entry.state == .today || entry.state == .boarding {
      Text("\(Image(systemName: "airplane")) \(snapshot.isPrivate ? "Flight" : snapshot.flight ?? "Flight") in \(snapshot.departureDate, style: .relative)")
    } else if let snapshot = entry.snapshot, entry.state == .upcoming {
      let zone = snapshot.departureTimeZone
      let when = [
        snapshot.departureDate.formatted(.dateTime.weekday(.abbreviated).hour().minute().on(zone)),
        zoneHint(zone, at: snapshot.departureDate),
      ].compactMap { $0 }.joined(separator: " ")
      Text("\(Image(systemName: "airplane")) \(when)")
    } else {
      Text("\(Image(systemName: "airplane")) \(headline(entry))")
    }
  }
}
