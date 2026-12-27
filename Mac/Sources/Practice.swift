import Foundation

/// Snapshot the order at the start of a round. Recording a result can
/// change the next due date but must not reorder a round in progress.
struct Practice {
  private let cards: [Card]
  private(set) var index = 0
  private(set) var quiz: RecallQuiz
  private(set) var nextDue: Date?

  var count: Int { cards.count }
  var card: Card { cards[index] }
  var last: Bool { index + 1 == count }
  var answered: Bool { quiz.firstOutcome != nil }

  init?(_ saved: [Card], now: Date = .now) {
    cards = Card.prioritized(
      saved.filter {
        $0.from == .zh && $0.to == .en && $0.lesson != nil
      }, at: now)
    guard let first = cards.first?.lesson else { return nil }
    quiz = RecallQuiz(first, from: .zh, to: .en)
  }

  mutating func advance() -> Bool {
    guard !last, let lesson = cards[index + 1].lesson else { return false }
    index += 1
    quiz = RecallQuiz(lesson, from: .zh, to: .en)
    nextDue = nil
    return true
  }

  @MainActor mutating func choose(_ number: Int, store: StudyStore, now: Date = .now) {
    guard !answered, (1...quiz.options.count).contains(number) else { return }
    quiz.choose(quiz.options[number - 1])
    if let result = quiz.firstOutcome {
      store.record(result, for: card, now: now)
      nextDue = store.cards.first { $0.id == card.id }?.due
    }
  }
}
