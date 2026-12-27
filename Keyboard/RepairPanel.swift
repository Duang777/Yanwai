import SwiftUI

struct RepairPanel: View {
  let options: [RepairSuggestion]
  let colors: KeyColors
  let cancel: () -> Void
  let choose: (RepairSuggestion) -> Void

  private func mark(_ text: String, against other: String) -> AttributedString {
    let (prefix, suffix) = CommitReview.difference(from: text, to: other)
    var changed = AttributedString(text.dropFirst(prefix).dropLast(suffix))
    changed.backgroundColor = colors.marker
    return AttributedString(text.prefix(prefix)) + changed + AttributedString(text.suffix(suffix))
  }

  private func change(_ edit: RepairSuggestion.Edit) -> some View {
    HStack(spacing: 6) {
      Text(edit.word).font(.subheadline.bold()).lineLimit(1)
      Text(edit.raw).strikethrough().opacity(0.7)
      Image(systemName: "arrow.right").font(.caption2.bold())
      Text(mark(edit.replacement, against: edit.raw)).bold()
    }.font(.subheadline.monospaced()).lineLimit(1).minimumScaleFactor(0.68)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(edit.word + "，" + edit.raw + " 改成 " + edit.replacement)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label("检查拼音", systemImage: "text.magnifyingglass").font(.headline)
        Spacer()
        Button("保留原拼", action: cancel).frame(minHeight: 40)
      }
      Text("选一句修正拼音，确认候选后才上屏。").font(.footnote).opacity(0.82)
      ScrollView {
        VStack(spacing: 6) {
          ForEach(options) { option in
            Button {
              choose(option)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 5) {
                  Text(option.text).font(.body.bold()).multilineTextAlignment(.leading)
                  ForEach(option.edits) { edit in change(edit) }
                }
                Spacer()
                if option.edits.count > 1 {
                  Text("改两处").font(.caption.bold()).fixedSize()
                }
                Image(systemName: "arrow.up.left").font(.subheadline)
              }.padding(.horizontal, 13).padding(.vertical, 9)
                .background(colors.cap, in: RoundedRectangle(cornerRadius: 12))
            }
          }
        }
      }
    }.padding(.horizontal, 12).padding(.vertical, 5)
  }
}
