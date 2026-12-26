import SwiftUI

/// Word tiles use their natural widths, wrapping across as many lines as the sentence needs.
struct WordFlow: Layout {
  var gap: CGFloat = 7

  private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var rowHeight: CGFloat = 0
    var used: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
      if x > 0 && x + size.width > width {
        x = 0
        y += rowHeight + gap
        rowHeight = 0
      }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      used = max(used, x + size.width)
      rowHeight = max(rowHeight, size.height)
      x += size.width + gap
    }
    return (CGSize(width: used, height: y + rowHeight), frames)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(width: proposal.width ?? 10000, subviews: subviews).size
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let rows = arrange(width: bounds.width + 0.5, subviews: subviews)
    for (view, frame) in zip(subviews, rows.frames) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        anchor: .topLeading, proposal: ProposedViewSize(frame.size))
    }
  }
}

struct FocusPicker: View {
  let lesson: Lesson
  let from, to: Language
  let keyboard: KeyColors?
  private var compact: Bool { keyboard != nil }
  private var accent: Color { keyboard?.accent ?? look.tint }
  private var inverse: Color { keyboard?.inverse ?? look.foreground }
  private var surface: Color { keyboard?.cap ?? .fog }
  private var ink: Color { keyboard?.ink ?? .ink }
  let actionTitle: String
  let cancel: () -> Void
  let apply: (Lesson) -> Void
  @Environment(\.appLook) private var look
  @State private var selection: FocusSelection
  @State private var player = Pronouncer()
  @State private var resolving = false
  @State private var failure = false

  init(
    _ lesson: Lesson, from: Language, to: Language, keyboard: KeyColors? = nil,
    actionTitle: String = "应用重点", cancel: @escaping () -> Void, apply: @escaping (Lesson) -> Void
  ) {
    self.lesson = lesson
    self.from = from
    self.to = to
    self.keyboard = keyboard
    self.actionTitle = actionTitle
    self.cancel = cancel
    self.apply = apply
    let sentence = FocusText(lesson.text(to), language: to)
    _selection = State(
      initialValue: FocusSelection(sentence: sentence, current: lesson.span(in: to)))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 5 : 16) {
      HStack {
        Text("选学习重点").font(compact ? .headline : .title2.bold())
        Spacer()
        Button("取消", action: cancel).frame(minWidth: 44, minHeight: 40)
      }
      Text(selection.anchor == nil ? "点一个词，或依次点短语的开头和结尾。" : "再点结尾选整段，或直接应用这个词。")
        .font(.subheadline).foregroundStyle(ink.opacity(0.78))
      ScrollView {
        WordFlow(gap: compact ? 5 : 8) {
          ForEach(selection.sentence.tokens) { token in
            let active = selection.range?.contains(token.id) == true
            Button {
              player.stop()
              selection.tap(token.id)
              failure = false
            } label: {
              Text(token.text).font(.body.weight(.semibold))
                .padding(.horizontal, compact ? 10 : 13).frame(
                  minWidth: 40, minHeight: compact ? 38 : 44
                )
                .background(active ? accent : surface, in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(active ? inverse : ink)
            }.buttonStyle(.plain)
              .accessibilityAddTraits(active ? .isSelected : [])
              .accessibilityValue("第 \(token.id+1) 项")
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if !compact {
          Text(lesson.text(from)).font(.subheadline).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
        }
      }.disabled(resolving)
      if failure { Text("无法选择这段文字，请重新选择。").font(.footnote) }
      if let span = selection.selected {
        HStack(spacing: 10) {
          Button {
            player.play(.focus, text: span.text, language: to)
          } label: {
            Image(systemName: player.mode == nil ? "speaker.wave.2.fill" : "stop.fill")
              .frame(width: 44, height: 44).background(surface, in: Circle()).foregroundStyle(ink)
          }.accessibilityLabel("朗读选段")
          Text(span.text).font(.headline).lineLimit(2).truncationMode(.middle)
          Spacer()
          Button {
            resolving = true
          } label: {
            Text(actionTitle).font(.subheadline.bold()).padding(.horizontal, 14)
              .frame(minHeight: 44).background(accent, in: Capsule()).foregroundStyle(inverse)
              .fixedSize(horizontal: true, vertical: false)
          }.disabled(resolving)
        }
      }
    }
    .padding(compact ? 10 : 21)
    .task(id: resolving) {
      guard resolving, let span = selection.selected else { return }
      let result = await LearningEngine.shared.refocus(lesson, from: from, to: to, selection: span)
      guard !Task.isCancelled else { return }
      resolving = false
      if let result { apply(result) } else { failure = true }
    }
    .presentationBackground(Color.sheet)
    .onDisappear { player.stop() }
  }
}
