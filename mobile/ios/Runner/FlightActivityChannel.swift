import ActivityKit
import Flutter
import Foundation

/// The flight's Live Activity, started, updated and ended from the app
/// (`live_activity.dart`) over the `flight_activity` channel. Without a push
/// server, these are the only ways it changes.
enum FlightActivityChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.arsslensoft.bagtrail/flight_activity", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard #available(iOS 16.1, *) else {
        result(call.method == "available" ? false : nil)
        return
      }
      Task { @MainActor in result(await handle(call)) }
    }
  }

  @available(iOS 16.1, *)
  private static func handle(_ call: FlutterMethodCall) async -> Any? {
    switch call.method {
    case "available":
      return ActivityAuthorizationInfo().areActivitiesEnabled
    case "start", "update":
      guard let text = call.arguments as? String, let data = text.data(using: .utf8),
        let flight = try? JSONDecoder().decode(BoardSnapshot.self, from: data), let tripId = flight.tripId
      else { return FlutterError(code: "bad-snapshot", message: "Not a board snapshot", details: nil) }
      await show(flight, tripId: tripId, start: call.method == "start")
      return nil
    case "end":
      await endAll(except: nil)
      return nil
    default:
      return FlutterMethodNotImplemented
    }
  }

  /// Updates the activity of [tripId], or starts one when [start], and ends any for another trip.
  @available(iOS 16.1, *)
  private static func show(_ flight: BoardSnapshot, tripId: String, start: Bool) async {
    await endAll(except: tripId)
    // Stale once it should have landed: iOS ends an activity after 8 hours
    // anyway, so a long flight drops off the lock screen on the way.
    let stale = flight.arrivalDate ?? flight.departureDate.addingTimeInterval(12 * 3600)
    if let running = Activity<FlightActivityAttributes>.activities.first(where: { $0.attributes.tripId == tripId }) {
      if #available(iOS 16.2, *) {
        await running.update(ActivityContent(state: flight, staleDate: stale))
      } else {
        await running.update(using: flight)
      }
      return
    }
    guard start, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      if #available(iOS 16.2, *) {
        _ = try Activity.request(
          attributes: FlightActivityAttributes(tripId: tripId), content: ActivityContent(state: flight, staleDate: stale))
      } else {
        _ = try Activity.request(attributes: FlightActivityAttributes(tripId: tripId), contentState: flight)
      }
    } catch {
      NSLog("Could not start the flight's Live Activity: \(error)")
    }
  }

  @available(iOS 16.1, *)
  private static func endAll(except tripId: String?) async {
    for activity in Activity<FlightActivityAttributes>.activities where activity.attributes.tripId != tripId {
      if #available(iOS 16.2, *) {
        await activity.end(nil, dismissalPolicy: .immediate)
      } else {
        await activity.end(using: nil, dismissalPolicy: .immediate)
      }
    }
  }
}
