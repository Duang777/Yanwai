import SwiftUI

/// An isolated exercise. It has no reference to the draft, host or saved cards.
struct VariationDrill: View {
  let plan: VariationPlan
  let keyboard: KeyColors?
  let close: () -> Void
  @Environment(\.appLook) private var look
  @State private var player = Pronouncer()
  @State private var index = 0
  @State private var quiz: RecallQuiz?
  @State private var unavailable = false

  private var accent: Color { keyboard?.accent ?? look.tint }
  private var surface: Color { keyboard?.cap ?? .fog }
  private var ink: Color { keyboard?.ink ?? .ink }
  private var marker: Color { keyboard?.marker ?? look.highlight }
  private var last: Bool { index + 1 == plan.prompts.count }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("换词练习").font(.headline)
        Text("\(index + 1) / \(plan.prompts.count)").font(.caption.monospacedDigit()).opacity(0.7)
        Spacer()
        Button("返回原句", action: close).frame(minHeight: 44)
      }
      if let quiz {
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            Text(quiz.lesson.text(.zh)).font(.headline)
            Phrase(lesson: quiz.lesson, lang: .en, hidden: !quiz.solved, marker: marker)
              .font(.system(size: keyboard == nil ? 24 : 19, weight: .semibold, design: .rounded))
              .fixedSize(horizontal: false, vertical: true)
            if quiz.solved {
              if let reading = quiz.lesson.reading(.en) {
                Text(reading).font(.subheadline).opacity(0.8)
              }
              Text(quiz.lesson.teachingNote(.en)).font(.subheadline)
              if let feedback = player.feedback { Text(feedback).font(.caption) }
            } else {
              Text(
                quiz.mistake.map { "刚才选的是「\($0.meaning)」，再试一次。" }
                  ?? "原句用的是 " + plan.original.segments(.en).1 + "，这次该用哪一个？"
              )
              .font(.subheadline).opacity(0.8)
              let layout =
                keyboard == nil || quiz.options.contains(where: { $0.text.count > 14 })
                ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
              layout {
                ForEach(quiz.options) { option in
                  Button {
                    self.quiz?.choose(option)
                  } label: {
                    Text(option.text).font(.subheadline.weight(.medium))
                      .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                      .frame(maxWidth: .infinity, minHeight: 44)
                      .background(
                        quiz.mistake?.id == option.id ? marker : surface,
                        in: RoundedRectangle(cornerRadius: 12))
                  }
                }
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if quiz.solved {
          ListeningControls(
            player: player, text: quiz.lesson.text(.en), language: .en, focus: quiz.answer,
            surface: surface, ink: ink)
        }
        Button {
          if !quiz.solved {
            self.quiz?.reveal()
            return
          }
          player.stop()
          if last {
            close()
          } else {
            self.quiz = nil
            index += 1
          }
        } label: {
          HStack {
            Text(!quiz.solved ? "看答案" : last ? "完成练习" : "换一句")
            if quiz.solved { Image(systemName: last ? "checkmark" : "arrow.right") }
          }.font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            .background(quiz.solved ? accent : surface, in: RoundedRectangle(cornerRadius: 13))
            .foregroundStyle(quiz.solved ? keyboard?.inverse ?? look.foreground : ink)
        }
      } else if unavailable {
        Text("这句暂时无法练习，请返回原句。")
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .foregroundStyle(ink).buttonStyle(.plain)
    .padding(.horizontal, keyboard == nil ? 20 : 12).padding(.bottom, 10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .task(id: index) {
      let request = plan.prompts[index]
      let result = await LearningEngine.shared.local(request)
      guard !Task.isCancelled else { return }
      guard let item = result.first, item.personal?.kind == .pattern else {
        unavailable = true
        return
      }
      quiz = RecallQuiz(item, from: .zh, to: .en)
    }
    .onDisappear { player.stop() }
  }
}
