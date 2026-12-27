import SwiftUI

struct StudyPanel: View {
  let lesson: Lesson?
  let source, target: Language
  let player: Pronouncer
  let colors: KeyColors
  @Binding var quiz: RecallQuiz?
  let nextReview: Date?
  let append: (() -> Void)?
  let practice: ((VariationPlan) -> Void)?
  let close: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let quiz, !quiz.solved {
        question(quiz)
      } else {
        explanation(quiz?.lesson ?? lesson)
      }
      HStack(spacing: 10) {
        Button(action: close) { Label("返回键盘", systemImage: "keyboard").pill(height: 44) }
        if let append { Button("追加译文", action: append).pill(height: 44) }
        if let lesson {
          Button {
            player.stop()
            if var question = quiz, !question.solved {
              question.reveal()
              quiz = question
            } else {
              quiz = quiz == nil ? RecallQuiz(lesson, from: source, to: target) : nil
            }
          } label: {
            Text(quiz == nil ? "遮词练习" : quiz?.solved == true ? "回到原句" : "看答案").pill(
              true, height: 44)
          }
        }
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func question(_ question: RecallQuiz) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        Text(
          question.lesson.text(source)
            + (question.lesson.personal == nil ? " · " + question.lesson.intent : "")
        ).font(.headline)
        Phrase(lesson: question.lesson, lang: target, hidden: true, marker: colors.marker)
          .font(.title2)
        Text(question.mistake.map { "再试试。这个选项来自「\($0.meaning)」。" } ?? "先自己说一遍，再选出缺少的部分。")
          .font(.footnote).foregroundStyle(colors.ink.opacity(0.8))
        let layout =
          question.options.contains { $0.text.count > 24 }
          ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
          ForEach(question.options) { option in
            Button {
              quiz?.choose(option)
            } label: {
              Text(option.text).font(.system(size: 15, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                  question.mistake?.id == option.id ? colors.marker : colors.cap,
                  in: RoundedRectangle(cornerRadius: 12))
            }
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.defaultScrollAnchor(.center, for: .alignment)
  }

  private func explanation(_ item: Lesson?) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ScrollView {
        VStack(alignment: .leading, spacing: 5) {
          if let item {
            if item.personal != nil {
              HStack(spacing: 6) {
                Text(item.text(source)).font(.subheadline.weight(.medium))
                  .foregroundStyle(colors.ink.opacity(0.78)).frame(
                    maxWidth: .infinity, alignment: .leading)
                if quiz == nil, let practice,
                  let plan = VariationPlan(item, from: source, to: target)
                {
                  Button {
                    player.stop()
                    practice(plan)
                  } label: {
                    Label("换词练习", systemImage: "arrow.triangle.2.circlepath").font(.caption.bold())
                      .padding(.horizontal, 10).frame(height: 29).background(
                        colors.cap, in: Capsule()
                      )
                      .frame(height: 42)
                  }.fixedSize()
                }
              }
            }
            HStack {
              if let quiz {
                Text(quiz.revealed ? "参考答案" : "答对了").font(.subheadline.bold())
              }
              Phrase(lesson: item, lang: target, marker: colors.marker).font(
                .title3.weight(.medium))
            }
            if let reading = item.reading(target) {
              Text(
                (item.personal == nil ? target.readingLabel : item.readingTitle) + "  " + reading
              ).font(.subheadline)
            }
            if quiz != nil, let nextReview {
              Text("已更新短语进度 · 下次复习 " + nextReview.formatted(.relative(presentation: .named)))
                .font(.caption.weight(.semibold))
            }
            Text(item.teachingNote(target)).font(.subheadline).foregroundStyle(
              colors.ink.opacity(0.82))
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      if let feedback = player.feedback { Text(feedback).font(.caption).lineLimit(2) }
      ListeningControls(
        player: player, text: item?.text(target) ?? "",
        language: target, focus: item?.personal?.kind == .word ? nil : item?.segments(target).1,
        surface: colors.cap, ink: colors.ink)
    }
  }
}
