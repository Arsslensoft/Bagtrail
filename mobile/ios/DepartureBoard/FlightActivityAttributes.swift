import ActivityKit
import Foundation

/// The Live Activity of one trip's flight. Runner starts and updates it
/// (`FlightActivityChannel.swift`); the extension draws it
/// (`FlightLiveActivity.swift`). Its state is the board snapshot the app
/// writes for the widgets.
@available(iOS 16.1, *)
struct FlightActivityAttributes: ActivityAttributes {
  typealias ContentState = BoardSnapshot

  let tripId: String
}
