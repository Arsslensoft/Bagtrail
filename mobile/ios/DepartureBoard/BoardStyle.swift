import SwiftUI

/// The app's "Departure Board" colours (`tokens.dart`), with the default
/// violet accent, for each scheme.
struct BoardColors {
  let bg: Color
  let surface: Color
  let surface2: Color
  let ink: Color
  let text: Color
  let text2: Color
  let text3: Color
  let accent: Color
  let warn: Color

  static func of(_ scheme: ColorScheme) -> BoardColors {
    scheme == .dark
      ? BoardColors(
        bg: Color(hex: 0x08090C), surface: Color(hex: 0x111318), surface2: Color(hex: 0x1A1D24), ink: .white,
        text: Color(hex: 0xF2F4F7), text2: Color(hex: 0xA3A9B5), text3: Color(hex: 0x8A919D),
        accent: Color(hex: 0xB9A6FF), warn: Color(hex: 0xFFC56E))
      : BoardColors(
        bg: Color(hex: 0xF2F3F6), surface: .white, surface2: Color(hex: 0xECEEF2), ink: Color(hex: 0x11151E),
        text: Color(hex: 0x11141A), text2: Color(hex: 0x4B5360), text3: Color(hex: 0x5C6470),
        accent: Color(hex: 0x6747E0), warn: Color(hex: 0xB86E00))
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
  }
}

extension Font {
  /// Geist Mono, which the extension bundles, as the app's flip tiles use it.
  static func mono(_ size: CGFloat, semibold: Bool = true) -> Font {
    .custom(semibold ? "GeistMono-SemiBold" : "GeistMono-Medium", size: size)
  }
}

/// A code on still split-flap tiles: the app's `SplitFlap` at rest, since
/// widgets can't animate.
struct FlapTiles: View {
  let code: String
  var width: CGFloat = 22
  var height: CGFloat = 30
  var font: CGFloat = 16

  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let c = BoardColors.of(scheme)
    let top = scheme == .dark ? c.surface2.opacity(0.97) : c.surface
    let bottom = scheme == .dark ? c.surface2 : c.ink.opacity(0.045)
    HStack(spacing: 3) {
      ForEach(Array(code.enumerated()), id: \.offset) { _, char in
        ZStack {
          VStack(spacing: 0) {
            Rectangle().fill(top)
            Rectangle().fill(bottom)
          }
          Rectangle().fill(c.ink.opacity(scheme == .dark ? 0.35 : 0.12)).frame(height: 1)
          Text(String(char)).font(.mono(font)).foregroundColor(c.text)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: height / 5, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: height / 5, style: .continuous)
            .stroke(c.ink.opacity(scheme == .dark ? 0.06 : 0.1), lineWidth: 1))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(code)
  }
}
