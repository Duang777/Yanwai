import Foundation
import Testing

@testable import YanwaiCore

struct AdaptiveTests {
  private func sample(_ index: Int, level: Int = 0, target: Language = .en) -> Card {
    var card = Card(Lesson.all[index], from: .zh, to: target)
    card.successes = level
    return card
  }
  private func weak(_ index: Int) -> Card {
    var item = sample(index)
    item.record(.missed, at: .distantPast)
    return item
  }

  @Test func profileUsesReviewedCardsInOneDirection() {
    let few = StudyProfile(
      cards: [weak(0), weak(1), sample(2), sample(3, level: 4, target: .ja)], from: .zh, to: .en)
    #expect(few.reviewed == 2 && few.depth() == .standard)
    #expect(few.depth(for: weak(0)) == .guided)
    let advanced = StudyProfile(
      cards: [sample(0, level: 3), sample(1, level: 4), sample(2, level: 1)], from: .zh, to: .en)
    #expect(advanced.depth() == .challenge)
    #expect(advanced.depth(for: weak(2)) == .guided)
    let needsHelp = StudyProfile(
      cards: [weak(0), weak(1), sample(2, level: 4)], from: .zh, to: .en)
    #expect(needsHelp.depth() == .guided)
    #expect(needsHelp.depth(for: sample(2, level: 4)) == .challenge)
  }

  @Test func teachingDepthNeverAddsReviewRecordsToThePrompt() {
    let request = TutorRequest(input: .init("帮我开窗", from: .zh, to: .en))
    for depth in [CoachingDepth.guided, .challenge] {
      var adjusted = request
      adjusted.depth = depth
      #expect(adjusted.content == request.input.text)
      #expect(adjusted.instructions.hasSuffix(depth.instruction))
      #expect(adjusted.instructions != request.instructions)
    }
  }

  @Test func mixedRoundUsesTheFirstOutcomeAndNeverExceedsFive() {
    let cards = [
      weak(0), sample(1, level: 1), sample(2, level: 2), sample(3, level: 3), sample(4), sample(5),
    ]
    var round = PracticeRound(cards: cards, mode: .adaptive)
    #expect(round.cards.count == 5)
    for (i, mode) in [PracticeMode.choice, .assembly, .spelling, .listening, .choice].enumerated() {
      #expect(round.questionMode == mode)
      let recorded = round.recordFirst(i == 1 ? .missed : .correct, for: cards[i].id)
      #expect(recorded)
      let duplicate = round.recordFirst(.correct, for: cards[i].id)
      #expect(!duplicate)
      round.advance()
    }
    #expect(round.current == nil && round.retry == [cards[1]])
    #expect(PracticeRound(cards: cards, mode: .spelling).cards.count == 6)
    #expect(sample(0, level: 4, target: .ko).suggestedMode == .assembly)
  }

  @Test func dueMatchesNeverLeakAcrossDirectionOrUnrelatedText() {
    let now = Date()
    var future = sample(0)
    future.due = now.addingTimeInterval(3600)
    let items = Lesson.find("我来吧", from: .zh)
    let weakTask = weak(1)
    let cards = [future, weakTask, sample(2), weak(4)]
    #expect(
      Card.dueMatch(items, cards: cards, from: .zh, to: .en, at: now)?.id == weakTask.lessonID)
    #expect(Card.dueMatch(items, cards: cards, from: .zh, to: .ko, at: now) == nil)
    #expect(Card.dueMatch(items, cards: [future], from: .zh, to: .en, at: now) == nil)
  }
}
