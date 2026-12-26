import SwiftUI

enum KeyboardSkin: String, CaseIterable, Identifiable {
  case porcelain, mint, midnight
  var id: Self { self }

  var title: String {
    switch self {
    case .porcelain: "暖瓷"
    case .mint: "薄荷"
    case .midnight: "墨夜"
    }
  }

  var colors: KeyColors {
    switch self {
    case .porcelain:
      KeyColors(
        base: .tone(0xEDEAE4, 0x282623), cap: .tone(0xFFFFFF, 0x494642),
        function: .tone(0xD8D3CB, 0x383632), accent: .tone(0x292521, 0xF8E5BE),
        ink: .ink, inverse: .sheet, strip: .paper, marker: .butter)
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
    }
  }
}

extension Color {
  fileprivate init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}

struct KeyColors {
  let base, cap, function, accent, ink, inverse, strip, marker: Color
}

struct KeyboardKeyStyle: ButtonStyle {
  enum Role { case letter, function, action, space }
  let role: Role
  let colors: KeyColors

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
          size: role == .letter ? 22 : 16, weight: role == .letter ? .regular : .semibold,
          design: .rounded)
      )
      .foregroundStyle(role == .action && !configuration.isPressed ? colors.inverse : colors.ink)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        configuration.isPressed ? colors.marker : background,
        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
      )
      .shadow(color: .black.opacity(configuration.isPressed ? 0 : 0.19), radius: 0.4, y: 1)
      .offset(y: configuration.isPressed ? 1 : 0)
      .padding(.horizontal, 2.5).padding(.vertical, 4)
      .contentShape(Rectangle())
  }
}

struct KeyboardStylePicker: View {
  @Binding var selection: KeyboardSkin
  let close: () -> Void

  var body: some View {
    VStack(spacing: 9) {
      HStack {
        Text("键盘样式").font(.headline)
        Spacer()
        Button("完成", action: close).font(.body.weight(.medium))
          .frame(minWidth: 48, minHeight: 40)
      }
      HStack(spacing: 9) {
        ForEach(KeyboardSkin.allCases) { skin in
          Button {
            selection = skin
          } label: {
            VStack(spacing: 8) {
              miniature(skin.colors)
              HStack(spacing: 5) {
                Text(skin.title)
                if skin == selection { Image(systemName: "checkmark.circle.fill") }
              }.font(.subheadline.weight(.medium))
            }.frame(maxWidth: .infinity)
          }
          .accessibilityLabel(skin.title)
          .accessibilityAddTraits(skin == selection ? .isSelected : [])
        }
      }
      Text("在言外键盘中切换，其他 App 同样生效。").font(.footnote)
    }.padding(.horizontal, 12)
  }

  private func miniature(_ colors: KeyColors) -> some View {
    VStack(spacing: 5) {
      HStack(spacing: 4) {
        ForEach(["A", "B", "C"], id: \.self) { key in
          Text(key).font(.system(size: 14, weight: .medium)).foregroundStyle(colors.ink)
            .frame(maxWidth: .infinity, minHeight: 27)
            .background(colors.cap, in: RoundedRectangle(cornerRadius: 5))
        }
      }
      HStack(spacing: 4) {
        RoundedRectangle(cornerRadius: 4).fill(colors.function).frame(width: 18)
        RoundedRectangle(cornerRadius: 4).fill(colors.cap)
        RoundedRectangle(cornerRadius: 4).fill(colors.accent).frame(width: 24)
      }.frame(height: 15)
    }
    .padding(7).background(colors.base, in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(colors.ink.opacity(0.16), lineWidth: 1))
    .accessibilityHidden(true)
  }
}
