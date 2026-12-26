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
  static let paper = tone(0xF2F8F6, 0x101F20)
  static let sky = tone(0xD8F5EE, 0x173239)
  static let haze = tone(0xEDFBF2, 0x22413F)
  static let meadow = tone(0xA1E3C6, 0x32796B)
  static let turf = tone(0x78D3AF, 0x286759)
  static let deep = tone(0x0B705E, 0x85E4C7)
  static let brand = tone(0x087564, 0x087564)
  static let sheet = tone(0xFFFFFF, 0x1B3133)
  static let fog = tone(0xE2F3EE, 0x294346)
  static let rule = tone(0xD7EAE4, 0x0A181A)
  static let ink = tone(0x12332E, 0xEDF9F3)
  static let muted = tone(0x456961, 0xAECBC4)
  static let butter = tone(0xC0EEDC, 0x245C50)
  static let clay = tone(0xEB8C61, 0xF89D79)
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
      .fontDesign(.rounded)
  }
}

extension View {
  func paperCard() -> some View {
    self.padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.sheet, in: RoundedRectangle(cornerRadius: 26))
      .background(Color.rule, in: RoundedRectangle(cornerRadius: 26).offset(y: 3))
  }

  func pill(_ solid: Bool = false, height: CGFloat = 50) -> some View {
    self.font(.system(size: 16, weight: .bold, design: .rounded)).frame(
      maxWidth: .infinity, minHeight: height
    )
    .foregroundStyle(solid ? Color.white : .deep)
    .background(solid ? Color.brand : .fog, in: Capsule())
    .contentShape(Capsule())
  }
}
