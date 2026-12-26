import Foundation
import Testing

@testable import YanwaiCore

struct PersonalLearningTests {
  private var engine: LearningEngine {
    LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
  }

  @Test func wordsComeFromTheDraftAndDoNotSaveTheDraft() async throws {
    let text = "coffee and sunshine"
    #expect(Lesson.find(text, from: .en).isEmpty)
    let words = await engine.local(LearningRequest(text, from: .en, to: .zh))
    #expect(words.map { $0.text(.en) } == ["sunshine", "coffee"])
    #expect(words.map { $0.text(.zh) } == ["阳光", "咖啡"])
    let item = try #require(words.first)
    #expect(item.personal?.kind == .word)
    #expect(item.reading(.zh)?.contains("yáng") == true)
    let data = try JSONEncoder().encode(Card(item, from: .en, to: .zh))
    #expect(!String(decoding: data, as: UTF8.self).contains("coffee"))
  }

  @Test func chineseLookupFindsMultipleTermsWithoutClaimingATranslation() async throws {
    let words = await engine.local(LearningRequest("我的雨伞放在办公室", from: .zh, to: .en))
    #expect(words.contains { $0.text(.en) == "office" })
    let umbrella = try #require(words.first { $0.text(.en) == "umbrella" })
    #expect(umbrella.text(.zh) == "雨伞")
    #expect(umbrella.reading(.en) == "/əmbɹɛlə/")
    #expect(words.allSatisfy { $0.personal?.kind == .word })
  }

  @Test func dynamicFocusCreatesDifferentExercisesWithoutAlteringText() async throws {
    let request = LearningRequest("下班记得带伞", from: .zh, to: .en)
    let target = "Remember your umbrella after work."
    let lessons = await engine.make(request, translation: target, kind: .system)
    let umbrella = try #require(lessons.first { $0.intent == "umbrella" })
    let work = try #require(lessons.first { $0.intent == "work" })
    #expect(umbrella.text(.en, hidden: true) == "Remember your ____ after work.")
    #expect(work.text(.en, hidden: true) == "Remember your umbrella after ____.")
    for lesson in lessons {
      #expect(lesson.text(.en) == target && lesson.text(.zh) == request.text)
      let quiz = RecallQuiz(lesson, from: .zh, to: .en)
      #expect(quiz.answer == lesson.intent)
      #expect(Set(quiz.options.map(\.text)).count == 3)
      #expect(quiz.options.contains { $0.text == quiz.answer })
    }
  }

  @Test func transferPatternsRejectPartialMatchesAndQuestions() async throws {
    let db = engine
    let request = LearningRequest("我下周想去博物馆", from: .zh, to: .en)
    let items = await db.local(request)
    let first = try #require(items.first)
    #expect(first.text(.en) == "I want to go to the museum next week.")
    #expect(first.text(.en, hidden: true) == "I want to go to the ____ next week.")
    #expect(EverydaySentence.match(.init("我下周想去博物馆？", from: .zh, to: .en)) == nil)
    #expect(EverydaySentence.match(.init("我不想去博物馆", from: .zh, to: .en)) == nil)
    for target in [Language.ja, .ko, .zh] {
      let cards = await db.local(
        .init("I want to go to the museum next week.", from: .en, to: target))
      let lesson = try #require(cards.first)
      #expect(lesson.personal?.kind == .pattern)
      #expect(!lesson.text(target).isEmpty)
    }
  }

  @Test func inflectedWordRetainsItsOwnPronunciation() async throws {
    let matches = await engine.local(.init("my friends", from: .en, to: .zh))
    let first = try #require(matches.first)
    #expect(first.text(.en) == "friends")
    #expect(first.text(.zh) == "朋友")
    let notes = await engine.make(
      .init("你们是朋友", from: .zh, to: .en), translation: "You are friends.", kind: .edited)
    #expect(notes.first?.reading(.en) == "/fɹɛndz/")
  }

  @Test func missingDictionaryStillAllowsPersonalTranslation() async throws {
    let db = LearningEngine(url: nil)
    let input = LearningRequest("我刚到家", from: .zh, to: .en)
    #expect(await db.local(input).isEmpty)
    let result = await db.make(input, translation: "I just got home.", kind: .edited)
    let item = try #require(result.first)
    #expect(item.text(.en) == "I just got home.")
    #expect(item.reading(.en) == nil)
    #expect(await db.make(input, translation: "   ", kind: .system).isEmpty)
    #expect(await db.make(input, translation: input.text, kind: .system).isEmpty)
  }

  @Test @MainActor func onlySavedPairsReturnAfterRelaunchAndKeepTheirSchedule() async throws {
    let name = "study-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let request = LearningRequest("周五之前交报告", from: .zh, to: .en)
    let db = engine
    let notes = await db.make(
      request, translation: "Submit the report before Friday.", kind: .edited)
    let first = try #require(notes.first)
    let store = StudyStore(defaults: defaults)
    #expect(defaults.data(forKey: "cards") == nil)
    store.toggle(first)
    let card = try #require(store.cards.first)
    store.review(card, recalled: true)
    let restored = StudyStore(defaults: defaults)
    let newNotes = await db.make(
      request, translation: "Submit the report before Friday.", kind: .edited)
    let regenerated = try #require(newNotes.first)
    #expect(restored.saved(regenerated))
    #expect(restored.existing(regenerated)?.successes == 1)
    #expect(restored.personalized([], for: request).first?.id == first.id)
    #expect(restored.personalized([], for: .init("周五", from: .zh, to: .en)).isEmpty)
    restored.target = .ko
    #expect(restored.personalized([], for: request).isEmpty)
    restored.remove(card)
    #expect(StudyStore(defaults: defaults).cards.isEmpty)
  }

  @Test func everydayPinyinCombinations() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Resources/Pinyin.tsv")
    let ime = Pinyin(tsv: try String(contentsOf: url, encoding: .utf8))
    for (key, value) in [
      "woxiangqubowuguan": "我想去博物馆", "womingtianxiangqutushuguan": "我明天想去图书馆",
      "qugongyuan": "去公园", "quchaoshi": "去超市", "yusan": "雨伞",
    ] {
      #expect(ime.candidates(key).first?.text == value)
    }
  }
}
