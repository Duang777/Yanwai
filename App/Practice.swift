import SwiftUI

struct Practice: View {
  let store: StudyStore
  @State private var round: PracticeRound
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appLook) private var look

  init(store: StudyStore, round: PracticeRound) {
    self.store = store
    _round = State(initialValue: round)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if let card = round.current, let lesson = card.lesson {
            if round.cards.count > 1 {
              ProgressView(value: Double(round.index + 1), total: Double(round.cards.count)).tint(
                look.tint)
            }
            if round.index == 0 && round.results.isEmpty {
              Picker(
                "练习模式",
                selection: Binding(
                  get: { round.mode }, set: { round = PracticeRound(cards: round.cards, mode: $0) })
              ) {
                ForEach(PracticeMode.allCases) { kind in Text(kind.rawValue).tag(kind) }
              }.pickerStyle(.segmented)
            }
            if round.mode == .adaptive {
              Text(card.practiceReason).font(.subheadline).foregroundStyle(Color.muted)
            }
            Exercise(
              card: card, lesson: lesson, mode: round.questionMode,
              last: round.cards.count == round.index + 1
            ) { outcome in
              if round.recordFirst(outcome, for: card.id) { store.record(outcome, for: card) }
            } next: {
              round.advance()
            }.id("\(round.id)-\(round.index)")
          } else {
            summary
          }
        }.padding(20)
      }.background(Mist()).scrollDismissesKeyboard(.interactively)
        .navigationTitle(
          round.current == nil
            ? "本轮结果" : "\(round.questionMode.rawValue) · \(round.index+1) / \(round.cards.count)"
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("关闭") { dismiss() } }
    }
  }

  private var summary: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text(round.retry.isEmpty ? "全部独立答对" : "再练 \(round.retry.count) 条").font(.largeTitle.bold())
      VStack(spacing: 16) {
        LabeledContent("首次答对", value: "\(round.correct)")
        LabeledContent("首次答错", value: "\(round.missed)")
        LabeledContent("直接看答案", value: "\(round.revealed)")
      }.paperCard()
      if !round.retry.isEmpty {
        Button {
          let retry = round.retry.map { old in store.cards.first(where: { $0.id == old.id }) ?? old
          }
          round = PracticeRound(cards: retry, mode: round.mode)
        } label: {
          Label("只重练未答对的", systemImage: "arrow.counterclockwise").pill(true)
        }
        ForEach(round.retry) { card in
          if let lesson = card.lesson {
            VStack(alignment: .leading, spacing: 7) {
              Text(lesson.text(card.from)).foregroundStyle(Color.muted)
              Phrase(lesson: lesson, lang: card.to, marker: look.highlight).font(.headline)
            }.paperCard()
          }
        }
      }
      Button("完成") { dismiss() }.frame(maxWidth: .infinity, minHeight: 46)
    }
  }
}

private struct Exercise: View {
  let card: Card
  let mode: PracticeMode
  let spellingFallback: Bool
  let last: Bool
  let record: (AnswerOutcome) -> Void
  let next: () -> Void
  @Environment(\.appLook) private var look
  @State private var quiz: RecallQuiz
  @State private var puzzle: SentencePuzzle?
  @State private var answer = ""
  @State private var wrong = false
  @State private var firstTry: String?
  private var canCheck: Bool { !WrittenAnswer.comparable(answer).isEmpty && !quiz.solved }
  private func check() {
    guard canCheck else { return }
    quiz.submit(answer, mode: mode)
    wrong = !quiz.solved
    if wrong && firstTry == nil { firstTry = answer }
  }
  @State private var voice = Pronouncer()
  @FocusState private var focused: Bool

  init(
    card: Card, lesson: Lesson, mode: PracticeMode, last: Bool,
    record: @escaping (AnswerOutcome) -> Void, next: @escaping () -> Void
  ) {
    self.card = card
    let question = RecallQuiz(lesson, from: card.from, to: card.to)
    let assembly = mode == .assembly ? SentencePuzzle(question.lesson, target: card.to) : nil
    spellingFallback = mode == .assembly && assembly == nil
    self.mode = spellingFallback ? .spelling : mode
    _puzzle = State(initialValue: assembly)
    self.last = last
    self.record = record
    self.next = next
    _quiz = State(initialValue: question)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(
        quiz.solved
          ? (quiz.revealed ? "参考答案" : quiz.hadMistake ? "这次答对了" : "答对了") : mode.instruction
      )
      .font(.title2.bold())
      if spellingFallback && !quiz.solved {
        Text("这张卡没有可重排的词块，改练重点拼写。").font(.subheadline).foregroundStyle(Color.muted)
      }
      if mode == .assembly && !quiz.solved {
        Text(quiz.lesson.text(card.from)).font(.title3.weight(.semibold))
      } else if mode == .listening && !quiz.solved {
        VStack(alignment: .leading, spacing: 12) {
          Label("听\(card.to.name)原句", systemImage: "headphones").font(.headline)
          ListeningControls(player: voice, text: quiz.lesson.text(card.to), language: card.to)
          if let feedback = voice.feedback {
            Text(feedback).font(.footnote).foregroundStyle(
              Color.muted)
          }
        }.paperCard()
      } else {
        VStack(alignment: .leading, spacing: 14) {
          Text(quiz.lesson.text(card.from)).font(.headline)
          Phrase(lesson: quiz.lesson, lang: card.to, hidden: !quiz.solved, marker: look.highlight)
            .font(.title.bold())
          if quiz.solved, let firstTry {
            Text("首次填写 · " + firstTry).font(.callout).foregroundStyle(Color.muted)
          }
          if quiz.solved { PronunciationGuide(lesson: quiz.lesson, language: card.to) }
        }.paperCard()
      }
      if quiz.solved {
        Button(action: next) { Text(last ? "查看结果" : "下一句").pill(true) }
      } else {
        if let tiles = Binding($puzzle) {
          Assembly(puzzle: tiles) {
            var current = tiles.wrappedValue
            quiz.submit(&current)
            tiles.wrappedValue = current
          }
        } else if mode == .choice {
          choices
        } else {
          TextField(mode == .spelling ? "填入缺少的部分" : "写下听到的句子", text: $answer, axis: .vertical)
            .lineLimit(1...4).autocorrectionDisabled().textInputAutocapitalization(.never)
            .focused($focused).paperCard()
            .onChange(of: answer) { _, new in
              wrong = false
              if new.count > 1200 { answer = String(new.prefix(1200)) }
            }
          if wrong, let hint = quiz.hint { Text(hint).font(.callout).foregroundStyle(Color.muted) }
          if !focused {
            Button(action: check) { Text("核对答案").pill(true) }
              .disabled(!canCheck).opacity(canCheck ? 1 : 0.5)
          }
        }
        Button("看答案") { quiz.reveal() }.frame(maxWidth: .infinity, minHeight: 44)
      }
    }
    .onChange(of: quiz.firstOutcome) { _, result in if let result { record(result) } }
    .onChange(of: quiz.solved) { _, solved in
      if solved {
        focused = false
        voice.stop()
      }
    }
    .onAppear { voice.completionMessage = "可以反复听，也可以切换慢速。" }
    .onDisappear { voice.stop() }
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Button("收起键盘") { focused = false }
        Spacer()
        Button("核对答案", action: check).disabled(!canCheck)
      }
    }
  }

  private var choices: some View {
    VStack(spacing: 12) {
      if let mistake = quiz.mistake {
        Text("这个选项来自「\(mistake.meaning)」，再试试。").foregroundStyle(Color.muted)
      }
      ForEach(quiz.options) { option in
        Button {
          quiz.choose(option)
        } label: {
          Text(option.text).font(.headline).padding(.horizontal, 8).frame(
            maxWidth: .infinity, minHeight: 52
          )
          .background(
            quiz.mistake?.id == option.id ? look.highlight : Color.sheet,
            in: RoundedRectangle(cornerRadius: 12))
        }
      }
    }
  }
}
