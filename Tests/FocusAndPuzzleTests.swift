import Foundation
import Testing

@testable import YanwaiCore

struct FocusAndPuzzleTests {
  @Test func contrastOptionsMatchTheSelectedExpression() {
    for (language, answer) in [
      (Language.en, "Want to go"), (.zh, "想去"), (.ko, "가고 싶어요"), (.ja, "行きたいです"),
    ] {
      let choices = EverydaySentence.alternatives(
        for: answer, from: language == .zh ? .en : .zh, to: language)
      #expect(choices.count == 3)
      #expect(
        !choices.contains { WrittenAnswer.comparable($0.text) == WrittenAnswer.comparable(answer) })
    }
    let walk = EverydaySentence.alternatives(for: "go for a walk", from: .zh, to: .en)
    #expect(Set(walk.map(\.text)) == ["go for a swim", "go for a run"])
    let unknown = EverydaySentence.alternatives(for: "find a way", from: .zh, to: .en)
    #expect(unknown.count >= 2 && unknown.allSatisfy { $0.text.contains(" ") })
  }

  private func lesson(_ translation: String, focus: String, language: Language = .en) -> Lesson {
    let pair = PersonalLesson(
      original: "原句", translated: translation, focus: focus, meaning: nil, reading: nil,
      kind: .edited)
    return Lesson(personal: pair, from: .zh, to: language)
  }

  @Test func tapsUseOriginalCharactersAndKeepPunctuation() {
    let line = FocusText("👩🏽‍💻 Let’s check-in,  then go!", language: .en)
    #expect(line.tokens.map(\.text) == ["Let’s", "check-in", "then", "go"])
    var selection = FocusSelection(sentence: line, current: nil)
    selection.tap(2)
    #expect(selection.selected?.text == "then")
    selection.tap(1)
    #expect(selection.selected == FocusSpan(start: 8, text: "check-in,  then"))
    selection.tap(0)
    selection.tap(-1)
    #expect(selection.selected == FocusSpan(start: 2, text: "Let’s"))
    #expect(line.span(from: 0, through: 4) == nil)
  }

  @Test func selectionWithMixedScripts() {
    let chinese = FocusText("到 A12 口见。", language: .zh)
    #expect(chinese.tokens.map(\.text) == ["到", "A12", "口", "见"])
    let japanese = FocusText("今、行きます！", language: .ja)
    #expect(japanese.span(from: 1, through: 4)?.text == "行きます")
    let korean = FocusText("같이 가요.", language: .ko)
    #expect(korean.span(from: 0, through: 3)?.text == "같이 가요")
  }

  @Test func wholeWordsAndCurrentSelectionAreValidated() async throws {
    let db = LearningEngine(url: nil)
    let results = await db.make(
      .init("派对上的艺术", from: .zh, to: .en), translation: "party art", kind: .ai, preferred: "art")
    let item = try #require(results.first)
    #expect(item.text(.en, hidden: true) == "party ____")
    let invalid = await db.refocus(
      item, from: .zh, to: .en, selection: .init(start: 1, text: "art"))
    #expect(invalid == nil)
    let hyphenated = await db.make(
      .init("登记", from: .zh, to: .en), translation: "check-in", kind: .edited)
    #expect(hyphenated.first?.personal?.focus == "check-in")
  }

  @Test func phraseReadingRequiresCompleteCoverage() async throws {
    let db = LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
    let base = lesson("We go for a walk.", focus: "walk")
    let phrase = await db.refocus(
      base, from: .zh, to: .en, selection: .init(start: 3, text: "go for a walk"))
    #expect(phrase?.reading(.en) == "/ɡoʊ fɔɹ ə wɔk/")
    #expect(phrase?.text(.en, hidden: true) == "We ____.")
    let unknown = lesson("Visit Qxzzyq now.", focus: "now")
    let updated = await db.refocus(
      unknown, from: .zh, to: .en, selection: .init(start: 0, text: "Visit Qxzzyq"))
    #expect(updated != nil)
    #expect(updated?.reading(.en) == nil)
  }

  @Test func legacyAndBrokenOffsets() throws {
    let old = #"{"original":"走","translated":"go go","focus":"go","kind":"自填译文"}"#
    var pair = try JSONDecoder().decode(PersonalLesson.self, from: Data(old.utf8))
    #expect(pair.valid && pair.span?.start == 0)
    for bad in [-1, 1, 4, Int.max] {
      pair.focusOffset = bad
      #expect(!pair.valid)
      #expect(pair.parts().1 == pair.translated)
    }
  }

  @Test @MainActor func repeatedWordKeepsIndependentHistory() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let db = LearningEngine(url: nil)
    let first = lesson("go and go", focus: "go")
    let result = await db.refocus(first, from: .zh, to: .en, selection: .init(start: 7, text: "go"))
    let last = try #require(result)
    #expect(last.text(.en, hidden: true) == "go and ____")
    let store = StudyStore(defaults: defaults)
    store.toggle(first)
    store.record(.correct, for: Card(first, from: .zh, to: .en))
    store.toggle(last)
    let duplicate = Lesson(personal: try #require(last.personal), from: .zh, to: .en)
    #expect(!store.addCopy(Card(duplicate, from: .zh, to: .en)))
    let restored = StudyStore(defaults: defaults)
    #expect(restored.existing(first)?.successes == 1)
    #expect(restored.existing(last)?.successes == 0)
    let items = restored.personalized([first, duplicate], for: .init("原句", from: .zh, to: .en))
    #expect(items.count == 2)
    #expect(restored.prioritizing(duplicate, among: items).map(\.id) == [last.id, first.id])
  }

  @Test @MainActor func preserveCuratedSensesAndRestoreOriginalCard() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let db = LearningEngine(url: nil)
    let store = StudyStore(defaults: defaults)
    let choices = Lesson.find("我来吧", from: .zh)
    let original = try #require(choices.first)
    let result = await db.refocus(
      original, from: .zh, to: .en, selection: .init(start: 8, text: "me"))
    let picked = try #require(result)
    store.toggle(picked)
    #expect(store.includingSavedFocuses(choices).map(\.id) == choices.map(\.id) + [picked.id])
    let restored = await db.refocus(picked, from: .zh, to: .en, selection: original.span(in: .en))
    #expect(restored?.id == original.id)
    store.target = .ja
    #expect(store.includingSavedFocuses(choices).count == choices.count)
  }

  @Test func incompletePuzzleDoesNotCountAndRetryRetainsFirstMiss() throws {
    let item = lesson("We go for a walk by the river.", focus: "go for a walk")
    var puzzle = try #require(SentencePuzzle(item, target: .en))
    let order = puzzle.tiles.sorted { $0.id < $1.id }
    #expect(order.map(\.text) == ["We", "go for a walk", "by", "the", "river"])
    #expect(order != puzzle.tiles)
    var quiz = RecallQuiz(item, from: .zh, to: .en)
    puzzle.place(order[0])
    puzzle.place(order[0])
    #expect(puzzle.placed.count == 1)
    quiz.submit(&puzzle)
    #expect(quiz.firstOutcome == nil)
    puzzle.remove(order[0])
    #expect(puzzle.remaining.count == 5)
    for i in [0, 1, 3, 2, 4] { puzzle.place(order[i]) }
    quiz.submit(&puzzle)
    #expect(!quiz.solved && puzzle.firstMismatch == 2)
    puzzle.reset(keepPrefix: true)
    #expect(puzzle.placed.map(\.id) == [0, 1])
    for tile in order.dropFirst(2) { puzzle.place(tile) }
    quiz.submit(&puzzle)
    #expect(quiz.solved && quiz.firstOutcome == .missed)
    puzzle.reset()
    #expect(puzzle.placed.isEmpty && puzzle.firstMismatch == nil)
  }

  @Test func equivalentTilesAreInterchangeable() throws {
    let item = lesson("The cat and the dog", focus: "cat")
    var puzzle = try #require(SentencePuzzle(item, target: .en))
    let order = puzzle.tiles.sorted { $0.id < $1.id }
    var quiz = RecallQuiz(item, from: .zh, to: .en)
    for i in [3, 1, 2, 0, 4] { puzzle.place(order[i]) }
    quiz.submit(&puzzle)
    #expect(quiz.solved && quiz.firstOutcome == .correct)
  }

  @Test func fallbackForUnsortableCardsAndChunkingForLongText() throws {
    #expect(SentencePuzzle(lesson("Hello!", focus: "Hello"), target: .en) == nil)
    #expect(SentencePuzzle(lesson("Go go!", focus: "go"), target: .en) == nil)
    let word = PersonalLesson(
      original: "coffee", translated: "咖啡", focus: "咖啡", meaning: nil, reading: nil, kind: .word)
    #expect(SentencePuzzle(Lesson(personal: word, from: .en, to: .zh), target: .zh) == nil)
    let phrase = lesson("今日も図書館に行きます。", focus: "図書館", language: .ja)
    let short = try #require(SentencePuzzle(phrase, target: .ja))
    #expect(short.tiles.contains { $0.text == "図書館" })
    let text = (0..<120).map { "word\($0)" }.joined(separator: " ")
    let long = try #require(SentencePuzzle(lesson(text, focus: "word33 word34"), target: .en))
    #expect(long.tiles.count <= 14)
    #expect(long.tiles.contains { $0.text == "word33 word34" })
    #expect(long.tiles.sorted { $0.id < $1.id }.map(\.text).joined(separator: " ") == text)
    let whole = try #require(
      SentencePuzzle(lesson("Good night!", focus: "Good night"), target: .en))
    #expect(whole.tiles.count == 2)
  }
}
