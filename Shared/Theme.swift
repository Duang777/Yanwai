import SwiftUI

extension Color {
  static func tone(_ light: Int, _ dark: Int) -> Color {
    Color(
      uiColor: UIColor { traits in
        let rgb = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: 1)
      })
  }
  static let paper = tone(0xf7f5f0, 0x161513)
  static let sheet = tone(0xffffff, 0x211f1c)
  static let fog = tone(0xeceae5, 0x2b2926)
  static let rule = tone(0xdad7d0, 0x484541)
  static let ink = tone(0x111111, 0xf4f2ed)
  static let muted = tone(0x65635f, 0xbcb9b4)
  static let butter = tone(0xf6e1a8, 0x624c23)
  static let clay = tone(0xd9714e, 0xf89d79)
}

struct Mark: View {
  var body: some View {
    ZStack {
      Circle().fill(Color.sheet).overlay(Circle().stroke(Color.rule, lineWidth: 0.6))
      Circle().fill(Color.clay).padding(8)
      Image(systemName: "waveform.path").font(.system(size: 29, weight: .medium))
    }.frame(width: 44, height: 44).accessibilityHidden(true)
  }
}

struct Phrase: View {
  let lesson: Lesson
  let lang: Language
  var hidden = false
  var marker: Color = .butter

  var body: some View {
    let parts = lesson.segments(lang)
    var focus = AttributedString(hidden ? "____" : parts.1)
    focus.backgroundColor = marker
    return Text(AttributedString(parts.0) + focus + AttributedString(parts.2))
      .fontDesign(lang == .en ? .serif : .default)
  }
}

extension View {
  func paperCard() -> some View {
    self.padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.sheet, in: RoundedRectangle(cornerRadius: 26))
      .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.rule, lineWidth: 0.6))
      .shadow(color: .black.opacity(0.04), radius: 16, y: 6)
  }

  func pill(_ solid: Bool = false, height: CGFloat = 50) -> some View {
    self.font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity, minHeight: height)
      .foregroundStyle(solid ? Color.sheet : .ink)
      .background(solid ? Color.ink : .sheet, in: Capsule())
      .overlay(Capsule().stroke(solid ? Color.ink : .rule, lineWidth: 0.8))
  }
}
