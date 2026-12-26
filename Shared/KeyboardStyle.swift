import SwiftUI

enum KeyboardSkin: String, CaseIterable, Identifiable {
  case cobalt, porcelain, mint, midnight, sakura, lilac, peach, lemon, forest, marine, neon,
    graphite
  var id: Self { self }

  var title: String {
    switch self {
    case .sakura: "樱雪"
    case .lilac: "香芋"
    case .peach: "夕橘"
    case .lemon: "柠檬"
    case .forest: "松林"
    case .marine: "深海"
    case .neon: "霓虹"
    case .graphite: "石墨"
    case .cobalt: "雾蓝"
    case .porcelain: "暖瓷"
    case .mint: "薄荷"
    case .midnight: "墨夜"
    }
  }

  var design: KeyboardDesign {
    switch self {
    case .sakura: .init(background: 0xFADEE7, cap: 0xFFF6FA, accent: 0xBB396C, radius: 15)
    case .lilac:
      .init(background: 0xE5DFFA, cap: 0xF9F7FF, accent: 0x7154BD, radius: 12, face: .serif)
    case .peach: .init(background: 0xFFE0C6, cap: 0xFFFAF0, accent: 0xCF4A1A, radius: 10)
    case .lemon:
      .init(
        background: 0xFFE500, cap: 0xFFFFFF, accent: 0x161616, radius: 5, face: .standard,
        shadow: false)
    case .forest:
      .init(background: 0x102E29, cap: 0x265047, accent: 0xF6D479, radius: 10, face: .serif)
    case .marine:
      .init(background: 0x081A38, cap: 0x16355E, accent: 0x6AE2FA, radius: 6, face: .standard)
    case .neon:
      .init(background: 0x1E1635, cap: 0x39285D, accent: 0xDF95FF, radius: 16, face: .mono)
    case .graphite:
      .init(
        background: 0x101010, cap: 0x303030, accent: 0xECECEC, radius: 4, face: .mono, shadow: false
      )
    case .porcelain: .init(background: 0xEDEAE4, cap: 0xFFFFFF, accent: 0x292521)
    case .mint: .init(background: 0xDBF2EB, cap: 0xFFFFFF, accent: 0x087564, radius: 11)
    case .midnight: .init(background: 0x191B25, cap: 0x383B4B, accent: 0xC7C5FF)
    case .cobalt: .init()
    }
  }

  var colors: KeyColors {
    switch self {
    case .cobalt:
      KeyColors(
        base: .tone(0xE1E8F0, 0x161E28), cap: .sheet,
        function: .tone(0xC8D3E1, 0x334256), accent: .tone(0x285AE9, 0x94B4FF),
        ink: .ink, inverse: .sheet, strip: .tone(0xF7FAFE, 0x212C3C), marker: .butter)
    case .porcelain:
      KeyColors(
        base: .tone(0xEDEAE4, 0x282623), cap: .tone(0xFFFFFF, 0x494642),
        function: .tone(0xD8D3CB, 0x383632), accent: .tone(0x292521, 0xF8E5BE),
        ink: .ink, inverse: .sheet, strip: .tone(0xF7F5F0, 0x161513),
        marker: .tone(0xF6E1A8, 0x624c23))
    case .mint:
      KeyColors(
        base: .tone(0xDBF2EB, 0x172F2B), cap: .tone(0xFFFFFF, 0x37514D),
        function: .tone(0xB2E1D4, 0x24433C), accent: .tone(0x087564, 0x9DE6D2),
        ink: .tone(0x12332D, 0xF0FFF9), inverse: .tone(0xFFFFFF, 0x163A31),
        strip: .tone(0xF5FFFC, 0x1C3831), marker: .tone(0xB1EFDA, 0x326558))
    case .midnight:
      KeyColors(
        base: Color(rgb: 0x191B25), cap: Color(rgb: 0x383B4B),
        function: Color(rgb: 0x282B39), accent: Color(rgb: 0xC7C5FF),
        ink: Color(rgb: 0xF4F3FE), inverse: Color(rgb: 0x1D1D38),
        strip: Color(rgb: 0x262835), marker: Color(rgb: 0x524C79))
    default: design.colors
    }
  }
}

extension Color {
  init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}

struct KeyColors {
  let base, cap, function, accent, ink, inverse, strip, marker: Color
}

extension KeyboardDesign {
  var colors: KeyColors {
    let ink = Self.darkText(on: background) ? 0x000000 : 0xFFFFFF
    let inverse = Self.darkText(on: accent) ? 0x000000 : 0xFFFFFF
    let fn = Self.blend(background, with: ink, percent: 10)
    let highlight = Self.blend(background, with: accent, percent: 25)
    return KeyColors(
      base: Color(rgb: background), cap: Color(rgb: cap), function: Color(rgb: fn),
      accent: Color(rgb: accent), ink: Color(rgb: ink), inverse: Color(rgb: inverse),
      strip: Color(rgb: background),
      marker: Color(
        rgb: Self.darkText(on: highlight) == Self.darkText(on: background) ? highlight : background)
    )
  }
  var fontDesign: Font.Design {
    switch face {
    case .standard: .default
    case .mono: .monospaced
    case .rounded: .rounded
    case .serif: .serif
    }
  }
}

struct KeyboardKeyStyle: ButtonStyle {
  let design: KeyboardDesign
  enum Role { case letter, function, action, space }
  let role: Role
  let colors: KeyColors

  var custom: Bool = false
  private var foreground: Color {
    if role == .action { return colors.inverse }
    guard custom else { return colors.ink }
    let keyColor =
      role == .function
      ? KeyboardDesign.blend(
        design.background, with: KeyboardDesign.darkText(on: design.background) ? 0 : 0xFFFFFF,
        percent: 10) : design.cap
    return KeyboardDesign.darkText(on: keyColor) ? .black : .white
  }

  private var background: Color {
    switch role {
    case .letter, .space: colors.cap
    case .function: colors.function
    case .action: colors.accent
    }
  }

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(
        .system(
          size: role == .letter ? CGFloat(design.size) : 16,
          weight: role == .letter ? .regular : .semibold,
          design: design.fontDesign)
      )
      .foregroundStyle(configuration.isPressed ? colors.ink : foreground)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        configuration.isPressed ? colors.marker : background,
        in: RoundedRectangle(cornerRadius: CGFloat(design.radius), style: .continuous)
      )
      .shadow(
        color: .black.opacity(configuration.isPressed || !design.shadow ? 0 : 0.19), radius: 0.4,
        y: 1
      )
      .offset(y: configuration.isPressed ? 1 : 0)
      .padding(.horizontal, 2.5).padding(.vertical, 4)
      .contentShape(Rectangle())
  }
}
