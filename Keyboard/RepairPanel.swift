import SwiftUI

struct RepairPanel: View {
  let options: [RepairSuggestion]
  let colors: KeyColors
  let cancel: () -> Void
  let choose: (RepairSuggestion) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label("检查拼音", systemImage: "text.magnifyingglass").font(.headline)
        Spacer()
        Button("保留原拼", action: cancel).frame(minHeight: 40)
      }
      Text("点选后只改拼音，确认候选才上屏。").font(.footnote).opacity(0.82)
      ScrollView {
        VStack(spacing: 6) {
          ForEach(options) { option in
            Button {
              choose(option)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 5) {
                  Text(option.text).font(.body.bold()).multilineTextAlignment(.leading)
                  HStack {
                    Text(option.oldKeys).strikethrough().opacity(0.75)
                    Image(systemName: "arrow.right")
                    Text(option.newKeys).bold()
                  }.font(.subheadline.monospaced())
                }
                Spacer()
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
