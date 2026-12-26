import SwiftUI
import WidgetKit

/// The extension's widgets: the departure board on the home and lock
/// screen, and the flight's Live Activity.
@main
struct DepartureBoardBundle: WidgetBundle {
  var body: some Widget {
    DepartureBoardWidget()
    FlightLiveActivity()
  }
}
