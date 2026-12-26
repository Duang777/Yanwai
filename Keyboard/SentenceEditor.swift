import SwiftUI

/// Work on a draft. Only confirmation hands the whole sentence back to InputSession.
struct SentenceEditor: View {
  let typing: InputSession
  let colors: KeyColors
  let close: () -> Void
  private let original: [SentencePart]
  private let revision: Int
  @State private var parts: [SentencePart]
  @State private var selected = 0

  init(path: SentencePath, typing: InputSession, colors: KeyColors, close: @escaping () -> Void) {
    self.typing = typing
    self.colors = colors
    self.close = close
    original = path.parts
    revision = typing.revision
    _parts = State(initialValue: path.parts)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("点词修改").font(.headline)
        Spacer()
        Button("还原") { parts = original }.disabled(parts == original).opacity(
          parts == original ? 0.5 : 1)
        Button("返回", action: close).frame(width: 60, height: 38)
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
                selected == index ? colors.accent : colors.cap,
                in: RoundedRectangle(cornerRadius: 10))
            }.accessibilityLabel("修改" + part.text).accessibilityAddTraits(
              selected == index ? .isSelected : [])
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Text(original[selected].spelling + " · 选择替换词").font(.caption.bold()).opacity(0.76)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(typing.alternatives(for: original[selected]), id: \.self) { word in
            Button {
              parts[selected].text = word
            } label: {
              Text(word).font(.headline).padding(.horizontal, 12).frame(minWidth: 40, minHeight: 40)
                .background(
                  parts[selected].text == word ? colors.marker : colors.cap, in: Capsule())
            }.accessibilityLabel("替换为" + word)
          }
        }
      }.frame(height: 42).id(selected)
      Button {
        typing.confirmSentence(parts, at: revision)
        close()
      } label: {
        Text("整句上屏").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
          .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule())
      }
    }.padding(.horizontal, 12).padding(.vertical, 6)
  }
}
