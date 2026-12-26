import Foundation

/// A small cloze task. Only the quiz changes when a learner taps a choice.
struct RecallQuiz {
  struct Option: Identifiable {
    let text: String
    let meaning: String
    var id: String { text }
  }

  let lesson: Lesson
  let source, target: Language
  let options: [Option]
  let answer: String
  private(set) var mistake: Option?
  private(set) var solved = false
  private(set) var hadMistake = false
  private(set) var firstOutcome: AnswerOutcome?

  private(set) var hint: String?

  mutating func submit(_ text: String, mode: PracticeMode) {
    guard !solved, mode == .spelling || mode == .listening, !WrittenAnswer.comparable(text).isEmpty
    else { return }
    let expected = mode == .listening ? lesson.text(target) : answer
    hint = WrittenAnswer.hint(for: text, expected: expected, language: target)
    evaluate(hint == nil)
  }

  mutating func submit(_ puzzle: inout SentencePuzzle) {
    guard !solved, let correct = puzzle.check() else { return }
    evaluate(correct)
  }

  private mutating func evaluate(_ correct: Bool) {
    if firstOutcome == nil { firstOutcome = correct ? .correct : .missed }
    solved = correct
    if !correct { hadMistake = true }
  }

  init(_ original: Lesson, from: Language, to: Language) {
    let item = original.practiceExample(from: from)
    let correct = item.segments(to).1
    lesson = item
    source = from
    target = to
    answer = correct
    var choices = [Option(text: correct, meaning: item.text(from))]
    if item.personal != nil {
      let extra = EverydaySentence.alternatives(for: correct, from: from, to: to)
      choices.append(contentsOf: extra.shuffled().prefix(2))
      options = choices.shuffled()
      return
    }
    // Fixed contrast sets avoid multiple valid answers for near-synonyms.
    let contrasts: [String]
    switch item.id {
    case "coffee", "bill": contrasts = ["way", "late", "first"]
    case "task", "first": contrasts = ["coffee", "slow", "price"]
    case "near", "way", "late": contrasts = ["time", "meet", "price"]
    case "either", "any": contrasts = ["first", "bye", "late"]
    default: contrasts = ["price", "late", "tomorrow", "thanks"]
    }
    for id in contrasts {
      guard let other = Lesson.all.first(where: { $0.id == id }), other.id != item.id else {
        continue
      }
      let text = other.segments(to).1
      guard !choices.contains(where: { $0.text == text }) else { continue }
      choices.append(Option(text: text, meaning: other.text(from)))
      if choices.count == 3 { break }
    }
    options = choices.shuffled()
  }

  private(set) var revealed = false
  mutating func reveal() {
    guard !solved else { return }
    if firstOutcome == nil { firstOutcome = .revealed }
    revealed = true
    solved = true
    mistake = nil
  }

  mutating func choose(_ option: Option) {
    guard !solved, let choice = options.first(where: { $0.id == option.id }) else { return }
    evaluate(choice.text == answer)
    mistake = solved ? nil : choice
  }
}

extension Lesson {
  func practiceExample(from source: Language) -> Lesson {
    guard id == "bill", source == .zh else { return self }
    return Self.all.first { $0.id == "coffee" } ?? self
  }
}
