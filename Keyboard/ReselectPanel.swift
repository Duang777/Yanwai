import SwiftUI

struct ReselectPanel: View {
  let receipt: CommitReview
  let colors: KeyColors
  let showEnglish: Bool
  let cancel: () -> Void
  let choose: (Candidate?) -> Void

  private func label(_ value: String) -> AttributedString {
    let edges = CommitReview.difference(from: receipt.original, to: value)
    let shared = AttributedString(value.prefix(edges.prefix))
    var replacement = AttributedString(value.dropFirst(edges.prefix).dropLast(edges.suffix))
    replacement.backgroundColor = colors.marker
    return shared + replacement + AttributedString(value.suffix(edges.suffix))
  }

  private func removedText(_ value: String) -> String? {
    let edges = CommitReview.difference(from: receipt.original, to: value)
    guard edges.prefix + edges.suffix == value.count else { return nil }
    return String(receipt.original.dropFirst(edges.prefix).dropLast(edges.suffix))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label(receipt.isContinuation ? "重选续写" : "重选上屏内容", systemImage: "arrow.uturn.backward").font(
          .headline)
        Spacer()
        Button("取消", action: cancel).frame(minWidth: 52, minHeight: 40)
      }
      Text(receipt.isContinuation ? receipt.expected : receipt.original).font(.body.bold())
        .lineLimit(2).truncationMode(.head)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(
        receipt.isContinuation
          ? "只修改刚才追加的部分，保留前文" : receipt.alternatives.isEmpty ? "可撤回到拼音继续编辑" : "点选下方句子替换原文"
      ).font(.caption).opacity(
        0.75)
      ScrollView {
        VStack(spacing: 5) {
          ForEach(receipt.alternatives, id: \.self) { choice in
            Button {
              choose(choice)
            } label: {
              HStack {
                Text(label(receipt.display(choice))).font(.body.weight(.medium))
                  .multilineTextAlignment(
                    .leading)
                Spacer()
                if showEnglish, let phrase = receipt.englishFocus(for: choice) {
                  Text(phrase).font(.subheadline.weight(.medium)).foregroundStyle(
                    colors.ink.opacity(0.8)
                  ).lineLimit(2)
                }
                if let removed = removedText(receipt.display(choice)) {
                  Text("去掉「" + removed + "」").font(.caption).lineLimit(1).opacity(0.8)
                }
                Image(systemName: "arrow.up.left").font(.footnote).opacity(0.6)
              }.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 42)
                .background(colors.cap, in: RoundedRectangle(cornerRadius: 12))
            }.accessibilityLabel("替换为" + receipt.display(choice))
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Button {
        choose(nil)
      } label: {
        HStack {
          Image(systemName: "keyboard")
          Text(
            !receipt.questionMark.isEmpty ? "连同问号撤回到拼音" : receipt.raw.isEmpty ? "撤回这段续写" : "撤回到拼音"
          ).font(.subheadline.bold())
          Spacer()
          Text(receipt.raw).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
        }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44)
          .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule())
      }
    }.padding(.horizontal, 13).padding(.vertical, 7)
  }
}
