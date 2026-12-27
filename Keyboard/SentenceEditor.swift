import SwiftUI

/// Edits remain local until the user chooses to keep typing or commit.
struct SentenceEditor: View {
  let typing: InputSession
  let colors: KeyColors
  let close: () -> Void
  private let original: [SentencePart]
  private let revision: Int
  @State private var parts: [SentencePart]
  @State private var selected: Int
  @State private var tooLong = false

  init(path: SentencePath, typing: InputSession, colors: KeyColors, close: @escaping () -> Void) {
    self.typing = typing
    self.colors = colors
    self.close = close
    original = path.parts
    revision = typing.revision
    _parts = State(initialValue: path.parts)
    let focus = typing.wordSwitches.first?.id
    _selected = State(initialValue: path.parts.firstIndex(where: { $0.id == focus }) ?? 0)
  }

  var body: some View {
    let old = original[selected]
    let description =
      old.text == parts[selected].text
      ? old.text + " · " + old.spelling : old.text + " → " + parts[selected].text
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("点词修改").font(.headline)
        if parts != original {
          Text("已改 \(zip(parts,original).filter{$0 != $1}.count) 处").font(.caption).opacity(0.75)
        }
        Spacer()
        Button("还原") {
          parts = original
          tooLong = false
        }.disabled(parts == original).opacity(
          parts == original ? 0.5 : 1)
        Button("返回") {
          if typing.canRestoreCompact { typing.restoreCompact() }
          close()
        }.frame(width: 60, height: 38)
      }
      ScrollView {
        WordFlow(gap: 4) {
          ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
            Button {
              selected = index
            } label: {
              Text(part.text).font(.body.bold()).padding(.horizontal, 9).frame(
                minWidth: 38, minHeight: 38
              )
              .foregroundStyle(selected == index ? colors.inverse : colors.ink)
              .background(
                selected == index
                  ? colors.accent : part.text == original[index].text ? colors.cap : colors.marker,
                in: RoundedRectangle(cornerRadius: 10))
            }.accessibilityLabel("修改" + part.text).accessibilityAddTraits(
              selected == index ? .isSelected : [])
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack {
        Text(
          tooLong
            ? "超出 160 键，请缩短词语或整句上屏" : description
        )
        .font(.caption.bold()).lineLimit(1)
        Spacer()
        if !tooLong { Text("第 \(selected+1) / \(parts.count) 词").font(.caption.monospacedDigit()) }
      }.opacity(0.8)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(typing.alternatives(for: original[selected]), id: \.self) { word in
            Button {
              parts[selected].text = word
              tooLong = false
            } label: {
              Text(word).font(.headline).padding(.horizontal, 12).frame(minWidth: 40, minHeight: 40)
                .background(
                  parts[selected].text == word ? colors.marker : colors.cap, in: Capsule())
            }.accessibilityLabel("替换为" + word)
          }
        }
      }.frame(height: 42).id(selected)
      HStack(spacing: 8) {
        Button {
          if typing.continueSentence(parts, at: revision) { close() } else { tooLong = true }
        } label: {
          Label("继续输入", systemImage: "keyboard").font(.headline).frame(
            maxWidth: .infinity, minHeight: 44
          )
          .background(colors.cap, in: Capsule())
        }.accessibilityHint("保留改词并回到键盘，暂不上屏")
        Button {
          typing.confirmSentence(parts, at: revision)
          close()
        } label: {
          Text("整句上屏").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule())
        }
      }
    }.padding(.horizontal, 12).padding(.vertical, 6)
  }
}
