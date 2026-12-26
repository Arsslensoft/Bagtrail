import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Tag guard's reminders: taps reach flutter_local_notifications, and a
    // reminder still shows while the app is open.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // The app's own channels: the app lock's cover for the app switcher
    // (privacy_cover.dart), the flight's Live Activity (live_activity.dart),
    // and the text on photos (ocr.dart).
    let messenger = engineBridge.applicationRegistrar.messenger()
    PrivacyCoverChannel.register(with: messenger)
    FlightActivityChannel.register(with: messenger)
    TextReaderChannel.register(with: messenger)
  }
}
