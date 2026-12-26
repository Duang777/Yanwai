import Foundation
import Testing

@testable import YanwaiCore

struct ReviewTests {
  private let now = Date(timeIntervalSince1970: 100_000)
  private func card(_ index: Int) -> Card { Card(Lesson.all[index], from: .zh, to: .en) }

  @Test func earlyRepeatsCannotSkipLevels() {
    var item = card(1)
    item.record(.correct, at: now)
    let due = item.due
    item.record(.correct, at: now.addingTimeInterval(120))
    #expect(item.successes == 1)
    #expect(item.history?.correct == 2)
    #expect(item.due == due)
    #expect(!item.shouldPrompt(at: now))
    #expect(item.shouldPrompt(at: due))
    item.record(.correct, at: due)
    #expect(item.successes == 2)
    #expect(item.due.timeIntervalSince(due) == 3 * 86400)
  }

  @Test func aMistakeRequiresDelayedRecall() {
    var item = card(0)
    item.record(.missed, at: now)
    let due = now.addingTimeInterval(600)
    #expect(item.due == due)
    #expect(item.needsWork)
    item.record(.correct, at: now.addingTimeInterval(1))
    #expect(item.needsWork)
    #expect(item.due == due)
    item.record(.correct, at: due)
    #expect(!item.needsWork)
    #expect(item.successes == 1)
    #expect(item.history?.missed == 1)
    item.record(.revealed, at: due.addingTimeInterval(20))
    #expect(item.history?.revealed == 1)
    #expect(item.needsWork)
  }

  @Test func priorityIsStableAndRespectsDueDates() {
    var missed = card(0)
    missed.record(.revealed, at: now)
    let input = [card(1), card(2), missed]
    #expect(Card.prioritized(input, at: now) == input)
    #expect(Card.prioritized(input, at: now.addingTimeInterval(601)) == [missed, card(1), card(2)])
  }

  @Test func normalizedComparisonChecksTheWords() {
    #expect(
      WrittenAnswer.hint(for: " ＨＥＬＬＯ，world！", expected: "Hello, world.", language: .en) == nil)
    #expect(WrittenAnswer.hint(for: "It's   ON me", expected: "It’s on me.", language: .en) == nil)
    #expect(WrittenAnswer.hint(for: "我的 书", expected: "我的书。", language: .zh) == nil)
    #expect(WrittenAnswer.hint(for: "coffee", expected: "café", language: .en) != nil)
    #expect(WrittenAnswer.hint(for: "a part", expected: "apart", language: .en) != nil)
    #expect(
      WrittenAnswer.hint(
        for: "I want to go to the park.", expected: "I want to go to the zoo.", language: .en)?
        .contains("7") == true)
    #expect(WrittenAnswer.hint(for: "出かけた", expected: "出かける", language: .ja)?.contains("4") == true)
    #expect(WrittenAnswer.hint(for: "제가 할게요.", expected: "제가 할게요", language: .ko) == nil)
  }

  @Test func firstChoiceAndFirstAttemptNeverChange() throws {
    var quiz = RecallQuiz(Lesson.all[0], from: .zh, to: .en)
    let wrong = try #require(quiz.options.first { $0.text != quiz.answer })
    quiz.choose(wrong)
    #expect(quiz.firstOutcome == .missed)
    quiz.reveal()
    #expect(quiz.firstOutcome == .missed && quiz.revealed)
    var spelling = RecallQuiz(Lesson.all[0], from: .zh, to: .en)
    spelling.submit("  .! ", mode: .spelling)
    #expect(spelling.firstOutcome == nil)
    spelling.submit("on my", mode: .spelling)
    #expect(spelling.hint != nil)
    spelling.submit("ON ME.", mode: .spelling)
    #expect(spelling.solved && spelling.hadMistake)
    #expect(spelling.firstOutcome == .missed)
    var peek = RecallQuiz(Lesson.all[0], from: .zh, to: .en)
    peek.reveal()
    #expect(peek.firstOutcome == .revealed)
  }

  @Test func listeningChecksFullSentenceNotJustFocus() {
    var hearing = RecallQuiz(Lesson.all[0], from: .zh, to: .en)
    hearing.submit(hearing.answer, mode: .listening)
    #expect(!hearing.solved)
    hearing.submit(hearing.lesson.text(.en), mode: .listening)
    #expect(hearing.solved && hearing.firstOutcome == .missed)
  }

  @Test func roundLimitsRetriesToFirstMissesAndReveals() {
    let cards = [card(0), card(1), card(2)]
    var round = PracticeRound(cards: cards, mode: .spelling)
    round.advance()
    #expect(round.index == 0)
    let stale = !round.recordFirst(.correct, for: cards[2].id)
    #expect(stale)
    let wrong = round.recordFirst(.missed, for: cards[0].id)
    #expect(wrong)
    let repeatAttempt = !round.recordFirst(.correct, for: cards[0].id)
    #expect(repeatAttempt)
    round.advance()
    let correct = round.recordFirst(.correct, for: cards[1].id)
    #expect(correct)
    round.advance()
    let direct = round.recordFirst(.revealed, for: cards[2].id)
    #expect(direct)
    round.advance()
    #expect(round.current == nil)
    #expect(round.retry == [cards[0], cards[2]])
    #expect(round.correct == 1 && round.revealed == 1 && round.missed == 1)
  }

  @Test @MainActor func oldCardsKeepProgressAndDuplicateCopiesDoNotReplaceRecords() throws {
    let name = "study-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    var old = card(0)
    old.successes = 2
    let data = try JSONEncoder().encode([old])
    #expect(!String(decoding: data, as: UTF8.self).contains("history"))
    defaults.set(data, forKey: "cards")
    let store = StudyStore(defaults: defaults)
    #expect(store.cards.first?.successes == 2)
    store.record(.missed, for: old, now: now)
    #expect(!store.addCopy(card(0)))
    #expect(store.addCopy(card(1)))
    #expect(store.addCopy(Card(Lesson.all[0], from: .zh, to: .ja)))
    #expect(!store.addCopy(Card(Lesson.all[0], from: .en, to: .en)))
    let restored = StudyStore(defaults: defaults)
    #expect(restored.cards.count == 3)
    #expect(restored.existing(Lesson.all[0])?.history?.missed == 1)
  }

  @Test @MainActor func personalImportsKeepSeparateFocusWords() async throws {
    let name = "study-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = StudyStore(defaults: defaults)
    let engine = LearningEngine(url: nil)
    let request = LearningRequest("周五之前交报告", from: .zh, to: .en)
    let first = await engine.make(
      request, translation: "Submit the report before Friday.", kind: .edited)
    let second = await engine.make(
      request, translation: "Submit the report before Friday.", kind: .edited)
    #expect(first.count >= 2)
    for item in first { #expect(store.addCopy(Card(item, from: .zh, to: .en))) }
    for item in second { #expect(!store.addCopy(Card(item, from: .zh, to: .en))) }
    #expect(store.cards.count == first.count)
  }
}
