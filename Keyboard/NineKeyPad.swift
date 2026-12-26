import SwiftUI

struct NineKeyPad<DeleteKey: View>: View {
  let typing: InputSession
  let wardrobe: KeyboardWardrobe
  let symbols: () -> Void
  let latin: () -> Void
  @ViewBuilder let delete: () -> DeleteKey

  private var colors: KeyColors { wardrobe.colors }
  private func style(_ role: KeyboardKeyStyle.Role) -> KeyboardKeyStyle {
    KeyboardKeyStyle(design: wardrobe.design, role: role, colors: colors, custom: wardrobe.custom)
  }

  var body: some View {
    HStack(spacing: 0) {
      rail.frame(width: 64)
      VStack(spacing: 0) {
        ForEach(0..<3) { row in
          HStack(spacing: 0) {
            ForEach(1...3, id: \.self) { column in
              let digit = row * 3 + column
              let caption = digit == 1 ? "符号" : KeypadIndex.groups[digit].uppercased()
              Button {
                if digit == 1 { symbols() } else { typing.type(String(digit), composing: true) }
              } label: {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                  Text(String(digit)).font(.system(size: 12, weight: .medium, design: .rounded))
                    .opacity(0.66)
                  Text(caption).font(
                    .system(
                      size: min(20, CGFloat(wardrobe.design.size)), weight: .semibold,
                      design: wardrobe.design.fontDesign))
                }.lineLimit(1).minimumScaleFactor(0.68)
              }.buttonStyle(style(.letter)).accessibilityLabel("\(digit) \(caption)")
            }
          }
        }
      }
      VStack(spacing: 0) {
        delete()
        if typing.pinyin.isEmpty {
          Button("字母", action: latin).buttonStyle(style(.function)).accessibilityLabel("临时输入英文")
        } else if typing.containsDigits && typing.hasEnglish {
          Button(typing.englishOnly ? "全部" : "英词") { typing.filterEnglish() }.buttonStyle(
            style(.function))
        } else {
          Button {
            typing.moveInComposition(by: -1)
          } label: {
            Image(systemName: "chevron.left")
          }.buttonStyle(style(.function)).accessibilityLabel("拼音光标左移")
        }
        Button("26键") { typing.nineKeys = false }.buttonStyle(style(.function))
          .accessibilityLabel("切换到全键盘")
      }.frame(width: 60)
    }
  }

  @ViewBuilder private var rail: some View {
    if typing.readings.isEmpty {
      VStack(spacing: 0) {
        ForEach(["、", "？", "！"], id: \.self) { mark in
          Button(mark) { typing.type(mark, composing: false) }.buttonStyle(style(.function))
        }
      }
    } else {
      ScrollView(.vertical, showsIndicators: true) {
        VStack(spacing: 3) {
          ForEach(typing.readings, id: \.self) { reading in
            let selected = typing.chosenReading == reading
            Button {
              typing.chooseReading(reading)
            } label: {
              Text(reading).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(
                0.6
              )
              .frame(maxWidth: .infinity, minHeight: 38)
              .foregroundStyle(selected ? colors.inverse : colors.ink)
              .background(selected ? colors.accent : .clear, in: RoundedRectangle(cornerRadius: 9))
            }.accessibilityLabel("筛选拼音" + reading).accessibilityAddTraits(
              selected ? .isSelected : [])
          }
        }.padding(2)
      }.background(
        colors.function, in: RoundedRectangle(cornerRadius: CGFloat(wardrobe.design.radius))
      )
      .padding(.horizontal, 2.5).padding(.vertical, 4).id(typing.pinyin)
    }
  }
}
