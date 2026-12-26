import Flutter
import ImageIO
import Vision

/// Reads the text on a photo, for lib/features/tag_guard/ocr.dart: a scale's
/// display, a bag tag. Apple's Vision does it on the phone. Google's ML Kit,
/// which Android uses, isn't used here because on iOS nothing stops it from
/// sending its usage figures to Google.
enum TextReaderChannel {
  static let name = "com.arsslensoft.bagtrail/text_reader"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "readText", let path = (call.arguments as? [String: Any])?["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Reading takes a moment; Flutter takes results on the main thread.
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let lines = try read(URL(fileURLWithPath: path))
          DispatchQueue.main.async { result(lines) }
        } catch {
          let failure = FlutterError(code: "unreadable", message: error.localizedDescription, details: nil)
          DispatchQueue.main.async { result(failure) }
        }
      }
    }
  }

  private static func read(_ photo: URL) throws -> [[String: Any]] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Weights and tag numbers aren't words to correct.
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(url: photo, orientation: orientation(of: photo), options: [:]).perform([request])
    return (request.results ?? []).compactMap { observation in
      guard let line = observation.topCandidates(1).first else { return nil }
      return ["text": line.string, "confidence": Double(line.confidence)]
    }
  }

  /// Which way up the camera wrote the photo.
  private static func orientation(of photo: URL) -> CGImagePropertyOrientation {
    guard let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let value = properties[kCGImagePropertyOrientation] as? UInt32
    else { return .up }
    return CGImagePropertyOrientation(rawValue: value) ?? .up
  }
}
