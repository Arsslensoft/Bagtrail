// Draws the launcher icons for iOS and Android from the SVGs beside this
// script, using the SVG support in AppKit, so it needs macOS and no packages.
//
//   swift tool/icons/render.swift      from mobile/
//
// icon.svg, icon-dark.svg and icon-tinted.svg are the three iOS appearances.
// foreground.svg and monochrome.svg are the Android adaptive layers, on a
// 108 dp canvas with the mark inside the 66 dp safe circle; their background
// is the colour in res/values/ic_launcher_background.xml.
import AppKit

let here = URL(fileURLWithPath: CommandLine.arguments[0]).absoluteURL.deletingLastPathComponent()
let mobile = here.deletingLastPathComponent().deletingLastPathComponent()
let iosIcons = mobile.appendingPathComponent("ios/Runner/Assets.xcassets/AppIcon.appiconset")
let androidRes = mobile.appendingPathComponent("android/app/src/main/res")

/// The adaptive icon background, for the round icon older Androids show.
let violet = CGColor(srgbRed: 0x67 / 255, green: 0x47 / 255, blue: 0xE0 / 255, alpha: 1)

enum Shape { case square, rounded, circle }

func svg(_ name: String) -> NSImage {
  guard let image = NSImage(contentsOf: here.appendingPathComponent(name)) else {
    fatalError("cannot read \(name)")
  }
  return image
}

/// Writes [image] as a [size] px PNG. An opaque one has no alpha channel,
/// which the App Store asks of the iOS icon.
func write(_ image: NSImage, size: Int, to url: URL, opaque: Bool = false, shape: Shape = .square, fill: CGColor? = nil) {
  let alpha = opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast
  let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
  // Legacy launcher icons keep 2 dp of the 48 clear, as the Flutter template's did.
  let s = CGFloat(size)
  let inset = shape == .square ? 0 : s * 2 / 48
  let box = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: inset, dy: inset)
  switch shape {
  case .square: break
  case .rounded: ctx.addPath(CGPath(roundedRect: box, cornerWidth: box.width * 0.224, cornerHeight: box.width * 0.224, transform: nil))
  case .circle: ctx.addEllipse(in: box)
  }
  if shape != .square { ctx.clip() }
  if let fill {
    ctx.setFillColor(fill)
    ctx.fill(box)
  }
  NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
  image.draw(in: box)
  let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
  try! png.write(to: url)
  print(url.path.replacingOccurrences(of: mobile.path + "/", with: ""))
}

write(svg("icon.svg"), size: 1024, to: iosIcons.appendingPathComponent("AppIcon.png"), opaque: true)
write(svg("icon-dark.svg"), size: 1024, to: iosIcons.appendingPathComponent("AppIcon-dark.png"))
write(svg("icon-tinted.svg"), size: 1024, to: iosIcons.appendingPathComponent("AppIcon-tinted.png"), opaque: true)

let densities: [(String, CGFloat)] = [("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)]
for (name, scale) in densities {
  let dir = androidRes.appendingPathComponent("mipmap-\(name)")
  let launcher = Int(48 * scale), layer = Int(108 * scale)
  write(svg("icon.svg"), size: launcher, to: dir.appendingPathComponent("ic_launcher.png"), shape: .rounded)
  write(svg("foreground.svg"), size: launcher, to: dir.appendingPathComponent("ic_launcher_round.png"), shape: .circle, fill: violet)
  write(svg("foreground.svg"), size: layer, to: dir.appendingPathComponent("ic_launcher_foreground.png"))
  write(svg("monochrome.svg"), size: layer, to: dir.appendingPathComponent("ic_launcher_monochrome.png"))
}
