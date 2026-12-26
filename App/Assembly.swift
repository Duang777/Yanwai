import SwiftUI

struct Assembly: View {
  @Environment(\.appLook) private var look
  @Binding var puzzle: SentencePuzzle
  let submit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("你的顺序").font(.subheadline.weight(.semibold))
          Text("\(puzzle.placed.count) / \(puzzle.tiles.count)").font(.footnote.monospacedDigit())
            .foregroundStyle(Color.muted)
          Spacer()
          Button("重排") { puzzle.reset() }.disabled(puzzle.placed.isEmpty)
        }
        if puzzle.placed.isEmpty {
          Text("按顺序点下方词块，再点一次可以撤回。")
            .font(.subheadline).foregroundStyle(Color.muted).frame(minHeight: 46)
        } else {
          WordFlow {
            ForEach(puzzle.placed) { tile in
              tileView(tile, placed: true)
            }
          }
        }
      }.paperCard()
      if let mismatch = puzzle.firstMismatch {
        Text("从第 \(mismatch+1) 块开始检查语序。").font(.callout)
        if mismatch > 0 {
          Button("保留前 \(mismatch) 块，重排后面") { puzzle.reset(keepPrefix: true) }
            .font(.subheadline.weight(.semibold))
        }
      }
      if !puzzle.remaining.isEmpty {
        WordFlow {
          ForEach(puzzle.remaining) { tile in
            tileView(tile, placed: false)
          }
        }
      }
      Button(action: submit) { Text("核对语序").pill(true) }
        .disabled(!puzzle.complete).opacity(puzzle.complete ? 1 : 0.45)
    }
  }

  private func tileView(_ tile: SentencePuzzle.Tile, placed: Bool) -> some View {
    let flagged = puzzle.firstMismatch.map { puzzle.placed[$0].id == tile.id } ?? false
    return Button {
      if placed { puzzle.remove(tile) } else { puzzle.place(tile) }
    } label: {
      HStack(spacing: 5) {
        if flagged { Image(systemName: "arrow.triangle.swap") }
        Text(tile.text).font(.body.weight(.semibold))
      }
      .padding(.horizontal, 13).frame(minWidth: 42, minHeight: 44)
      .foregroundStyle(placed && !flagged ? look.foreground : Color.ink)
      .background(
        flagged ? look.highlight : placed ? look.tint : Color.sheet,
        in: RoundedRectangle(cornerRadius: 12))
    }.buttonStyle(.plain)
      .accessibilityLabel((placed ? "撤回" : "放入") + tile.text)
  }
}
