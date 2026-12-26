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
  static let paper = tone(0xEDF2F3, 0x10161B)
  static let sky = tone(0xFBFBF9, 0x0E1114)
  static let haze = tone(0xDCE8EE, 0x132029)
  static let deep = tone(0x2157DF, 0x8CABFF)
  static let brand = tone(0x255BEC, 0x254FD6)
  static let sheet = tone(0xFFFFFF, 0x1B2228)
  static let fog = tone(0xE7EEF1, 0x252E35)
  static let ink = tone(0x0B0D12, 0xF3F5F7)
  static let muted = tone(0x596572, 0xADB6C0)
  static let butter = tone(0xDFEAFF, 0x233F78)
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

  }
}

extension View {
  func paperCard() -> some View {
    self.padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.sheet, in: RoundedRectangle(cornerRadius: 20))

  }

  func pill(_ solid: Bool = false, height: CGFloat = 50) -> some View {
    modifier(LookButton(solid: solid, height: height))
  }
}
