import SwiftUI

struct NineKeyPad<DeleteKey: View>: View {
  let typing: InputSession
  let wardrobe: KeyboardWardrobe
  let symbols: () -> Void
  let latin: () -> Void
  @ViewBuilder let delete: () -> DeleteKey

  @State private var precise: InputSession.LetterChoice?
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
              let compactKey = digit == 1 && typing.canToggleCompact
              let caption =
                compactKey
                ? (typing.compactMode ? "普通" : "简拼")
                : digit == 1 ? "符号" : KeypadIndex.groups[digit].uppercased()
              Button {
                if compactKey {
                  typing.toggleCompact()
                } else if digit == 1 {
                  symbols()
                } else {
                  typing.type(String(digit), composing: true)
                }
              } label: {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                  Text(String(digit)).font(.system(size: 12, weight: .medium, design: .rounded))
                    .opacity(0.66)
                  Text(caption).font(
                    .system(
                      size: min(20, CGFloat(wardrobe.design.size)), weight: .semibold,
                      design: wardrobe.design.fontDesign))
                }.lineLimit(1).minimumScaleFactor(0.68)
              }.buttonStyle(
                style(compactKey ? (typing.compactMode ? .action : .function) : .letter)
              ).accessibilityLabel("\(digit) \(caption)")
                .highPriorityGesture(
                  DragGesture(minimumDistance: 22, coordinateSpace: .global).onEnded { value in
                    guard -value.translation.height > abs(value.translation.width) else { return }
                    precise = typing.letterChoice(for: digit)
                  }, including: digit == 1 ? .subviews : .all
                )
                .accessibilityActions {
                  if digit > 1 { Button("指定字母") { precise = typing.letterChoice(for: digit) } }
                }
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
    .allowsHitTesting(precise == nil)
    .accessibilityHidden(precise != nil)
    .overlay {
      if let precise { letterPanel(precise) }
    }
    .onChange(of: typing.revision) { _, _ in precise = nil }
    .onChange(of: typing.caret) { _, _ in precise = nil }
  }

  private func letterPanel(_ choice: InputSession.LetterChoice) -> some View {
    VStack(spacing: 0) {
      HStack {
        Text("指定字母 · \(choice.digit)").font(.headline)
        Spacer()
        Button("取消") { precise = nil }.frame(minWidth: 58, minHeight: 40)
      }.padding(.horizontal, 12).frame(height: 42)
      if choice.canReplace { letterRow(choice, replacing: true) }
      letterRow(choice, replacing: false)
      if !choice.canReplace {
        Text("选中的字母会加入拼音，选词后才上屏。")
          .font(.caption).opacity(0.75).frame(height: 35)
      }
    }.padding(.horizontal, 6).padding(.bottom, 4).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(colors.base)
  }

  private func letterRow(_ choice: InputSession.LetterChoice, replacing: Bool) -> some View {
    HStack(spacing: 0) {
      Text(replacing ? "替换前一键" : "追加字母").font(.subheadline.weight(.medium)).frame(width: 78)
      ForEach(Array(choice.letters), id: \.self) { letter in
        Button(String(letter).uppercased()) {
          typing.specifyLetter(String(letter), choice: choice, replacing: replacing)
          precise = nil
        }.buttonStyle(style(replacing ? .action : .letter))
          .accessibilityLabel(replacing ? "替换为 \(String(letter))" : "追加 \(String(letter))")
      }
    }.disabled(!replacing && typing.pinyin.count >= Pinyin.maxInput)
  }

  @ViewBuilder private var rail: some View {
    if typing.compactMode && !typing.compactLeads.isEmpty {
      let revision = typing.revision
      VStack(spacing: 0) {
        if typing.canCommitCompactQuestion {
          Button("？") {
            guard typing.revision == revision else { return }
            typing.type("？", composing: false)
          }.buttonStyle(style(.function)).frame(height: 44)
            .accessibilityLabel("首选句加问号上屏")
        }
        ScrollView(.vertical, showsIndicators: false) {
          VStack(spacing: 3) {
            Text("开头").font(.caption2).opacity(0.8)
            ForEach(typing.compactLeads, id: \.text) { lead in
              let chosen = typing.compactLead == lead
              Button {
                typing.chooseCompactLead(lead, at: revision)
              } label: {
                Text(lead.text).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(
                  0.7
                )
                .frame(maxWidth: .infinity, minHeight: 39)
                .foregroundStyle(chosen ? colors.inverse : colors.ink)
                .background(
                  chosen ? colors.accent : colors.cap, in: RoundedRectangle(cornerRadius: 10))
              }.accessibilityLabel("筛选开头" + lead.text).accessibilityAddTraits(
                chosen ? .isSelected : [])
            }
          }.padding(.horizontal, 3).padding(.vertical, 4)
        }
      }
    } else if typing.readings.isEmpty {
      VStack(spacing: 0) {
        ForEach(["、", "？", "！"], id: \.self) { mark in
          Button(mark) { typing.type(mark, composing: false) }.buttonStyle(style(.function))
        }
      }
    } else {
      ScrollView(.vertical, showsIndicators: true) {
        VStack(spacing: 3) {
          ForEach(typing.readings, id: \.self) { reading in
            let fixed = typing.fixedReading == reading
            let selected = fixed || typing.chosenReading == reading
            Button {
              typing.chooseReading(reading)
            } label: {
              Text(fixed ? reading + " ×" : reading).font(.subheadline.weight(.semibold)).lineLimit(
                1
              ).minimumScaleFactor(
                0.6
              )
              .frame(maxWidth: .infinity, minHeight: 38)
              .foregroundStyle(selected ? colors.inverse : colors.ink)
              .background(selected ? colors.accent : .clear, in: RoundedRectangle(cornerRadius: 9))
            }.accessibilityLabel((fixed ? "解除固定读音" : "筛选拼音") + reading).accessibilityAddTraits(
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
