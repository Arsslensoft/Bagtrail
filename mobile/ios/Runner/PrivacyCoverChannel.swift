import Flutter
import UIKit

/// The app lock's cover for the app switcher, answered for
/// lib/features/app_lock/privacy_cover.dart. While the lock is on, a plain
/// view with a lock covers each window as the app stops being active, so
/// the snapshot iOS takes of it shows nothing of the trips. It goes again
/// when the app is active.
///
/// It listens for the scene notifications rather than overriding
/// SceneDelegate's methods, which FlutterSceneDelegate needs for Flutter's
/// own lifecycle.
final class PrivacyCoverChannel {
  static let name = "com.arsslensoft.bagtrail/privacy_cover"

  private static let shared = PrivacyCoverChannel()

  private var protected = false
  private var covers: [UIView] = []

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      shared.handle(call, result: result)
    }
    let center = NotificationCenter.default
    center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { note in
      shared.cover(note.object as? UIWindowScene)
    }
    center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
      shared.uncover()
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setProtected":
      protected = (call.arguments as? [String: Any])?["protected"] as? Bool ?? false
      if !protected { uncover() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func cover(_ scene: UIWindowScene?) {
    guard protected, covers.isEmpty, let scene else { return }
    for window in scene.windows where !window.isHidden {
      let cover = UIView(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      let lock = UIImageView(image: UIImage(systemName: "lock.fill"))
      lock.tintColor = .secondaryLabel
      lock.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
      lock.translatesAutoresizingMaskIntoConstraints = false
      cover.addSubview(lock)
      NSLayoutConstraint.activate([
        lock.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
        lock.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
      ])
      window.addSubview(cover)
      covers.append(cover)
    }
  }

  private func uncover() {
    covers.forEach { $0.removeFromSuperview() }
    covers.removeAll()
  }
}
