import ActivityKit
import SwiftUI
import WidgetKit

/// The next flight on the lock screen and in the Dynamic Island: a
/// countdown to departure with the gate, seat and route, then "In flight"
/// with the arrival time.
@available(iOSApplicationExtension 16.1, *)
struct FlightLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: FlightActivityAttributes.self) { context in
      FlightLockScreen(flight: context.state)
        .activityBackgroundTint(BoardColors.of(.dark).bg)
        .activitySystemActionForegroundColor(BoardColors.of(.dark).accent)
        .widgetURL(context.state.link)
    } dynamicIsland: { context in
      let flight = context.state
      let c = BoardColors.of(.dark)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          FlapTiles(code: flight.from ?? "···", width: 17, height: 23, font: 13).padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          FlapTiles(code: flight.to ?? "···", width: 17, height: 23, font: 13).padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(flight.flight ?? "Flight").font(.mono(13)).foregroundColor(c.text2)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
              Text(flightHeadline(flight)).font(.system(size: 12, weight: .semibold)).foregroundColor(c.text2)
              FlightTimer(flight: flight, size: 24).foregroundColor(c.accent)
            }
            Spacer()
            Text(flightDetails(flight)).font(.mono(13)).foregroundColor(c.text).multilineTextAlignment(.trailing)
          }
          .padding(.horizontal, 4)
        }
      } compactLeading: {
        HStack(spacing: 3) {
          Image(systemName: "airplane").foregroundColor(c.accent)
          if let to = flight.to { Text(to).font(.mono(12)) }
        }
      } compactTrailing: {
        FlightTimer(flight: flight, size: 12).frame(maxWidth: 52).foregroundColor(c.accent)
      } minimal: {
        Image(systemName: "airplane").foregroundColor(c.accent)
      }
      .widgetURL(flight.link)
      .keylineTint(c.accent)
    }
  }
}

/// Departed or not, at the moment the activity was last drawn.
@available(iOSApplicationExtension 16.1, *)
private func inFlight(_ flight: BoardSnapshot) -> Bool {
  flight.state(at: Date()) == .inFlight || flight.state == .inFlight
}

@available(iOSApplicationExtension 16.1, *)
func flightHeadline(_ flight: BoardSnapshot) -> String {
  if inFlight(flight) { return "In flight · lands in" }
  return flight.isDelayed ? "Delayed · departs in" : "Departs in"
}

/// `Gate K32 · Seat 14C`, or in flight the arrival time, on the clocks
/// where it lands.
@available(iOSApplicationExtension 16.1, *)
func flightDetails(_ flight: BoardSnapshot) -> String {
  if inFlight(flight), let arrival = flight.arrivalDate {
    return "Lands \(clockText(arrival, in: flight.arrivalTimeZone))"
  }
  return [flight.gate.map { "Gate \($0)" }, flight.seat.map { "Seat \($0)" }].compactMap { $0 }.joined(separator: " · ")
}

/// Counts down to departure, or to landing in flight, without updates.
@available(iOSApplicationExtension 16.1, *)
struct FlightTimer: View {
  let flight: BoardSnapshot
  var size: CGFloat

  var body: some View {
    let target = inFlight(flight) ? (flight.arrivalDate ?? flight.departureDate) : flight.departureDate
    Text(timerInterval: Date()...max(Date(), target), countsDown: true)
      .font(.mono(size))
      .monospacedDigit()
      .multilineTextAlignment(.trailing)
  }
}

@available(iOSApplicationExtension 16.1, *)
struct FlightLockScreen: View {
  let flight: BoardSnapshot

  var body: some View {
    let c = BoardColors.of(.dark)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        FlapTiles(code: flight.from ?? "···")
          .environment(\.colorScheme, .dark)
        Spacer()
        VStack(spacing: 2) {
          Image(systemName: "airplane").foregroundColor(c.accent)
          if let number = flight.flight { Text(number).font(.mono(11)).foregroundColor(c.text3) }
        }
        Spacer()
        FlapTiles(code: flight.to ?? "···")
          .environment(\.colorScheme, .dark)
      }
      HStack(alignment: .lastTextBaseline) {
        VStack(alignment: .leading, spacing: 1) {
          Text(flightHeadline(flight)).font(.system(size: 12, weight: .semibold)).foregroundColor(c.text2)
          FlightTimer(flight: flight, size: 26).foregroundColor(c.accent).multilineTextAlignment(.leading)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 2) {
          if let gate = flight.gateLine { Text(gate).font(.mono(14)).foregroundColor(c.text) }
          if inFlight(flight), let arrival = flight.arrivalDate {
            Text("Lands \(clockText(arrival, in: flight.arrivalTimeZone))").font(.system(size: 12)).foregroundColor(c.text2)
          } else if let seat = flight.seat {
            Text("Seat \(seat)").font(.system(size: 12)).foregroundColor(c.text2)
          }
        }
      }
    }
    .padding(16)
  }
}
