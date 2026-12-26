import SwiftUI

enum AppLook: String, CaseIterable, Identifiable {
  case voice = "声纹留白"
  case library = "夜读书房"
  case post = "旅行邮局"
  case lemon = "柠檬海报"
  var id: Self { self }

  var tint: Color {
    switch self {
    case .voice: Color(rgb: 0x131316)
    case .library: Color(rgb: 0xFFDB8A)
    case .post: Color(rgb: 0x1F3BFF)
    case .lemon: Color(rgb: 0x191919)
    }
  }

  var foreground: Color { self == .library ? .black : .white }
  var signal: Color {
    switch self {
    case .voice: Color(rgb: 0xEB6337)
    case .library: tint
    case .post: tint
    case .lemon: Color(rgb: 0x214EDD)
    }
  }
  var highlight: Color {
    switch self {
    case .voice: Color(rgb: 0xFFE1D1)
    case .library: Color(rgb: 0x226058)
    case .post: Color(rgb: 0xD8E4FF)
    case .lemon: Color(rgb: 0xFFE500)
    }
  }
  var paper: Color {
    switch self {
    case .voice: Color(rgb: 0xF5F5F9)
    case .library: Color(rgb: 0x0E0E12)
    case .post: Color(rgb: 0xE7EFFF)
    case .lemon: .white
    }
  }
  var font: Font.Design { self == .library ? .serif : self == .post ? .rounded : .default }
}

extension EnvironmentValues {
  @Entry var appLook = AppLook.voice
}

struct LookButton: ViewModifier {
  @Environment(\.appLook) var look
  let solid: Bool
  let height: CGFloat
  func body(content: Content) -> some View {
    content.font(.system(size: 16, weight: .semibold))
      .frame(maxWidth: .infinity, minHeight: height)
      .foregroundStyle(solid ? look.foreground : Color.ink)
      .background(solid ? look.tint : Color.fog, in: Capsule())
      .contentShape(Capsule())
  }
}
