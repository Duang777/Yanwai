import Foundation
import Testing

@testable import YanwaiCore

struct FollowUpTests {
  private var engine: LearningEngine {
    LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
  }

  @Test func combinationsRequireWholeSentenceAndPreservePolarity() async throws {
    let local = engine
    for (input, english, focus) in [
      ("我开完会再给你回电话", "I’ll call you back after the meeting.", "call you back"),
      ("等我忙完再回复你。", "I’ll get back to you when I’m done.", "get back to you"),
      ("我不会给你回电话", "I won’t call you back.", "call you back"),
      ("我不能给你回电话", "I can’t call you back.", "call you back"),
      ("她下班后不想给他打电话", "She doesn’t want to give him a call after work.", "give him a call"),
      ("你开完会再给我回电话", "Call me back after the meeting.", "Call me back"),
      ("你下课后别给我发消息", "Don’t send me a message after class.", "send me a message"),
      ("我们到家后，给他们发邮件", "We’ll email them when we get home.", "email them"),
      ("吃完午饭后，她再联系我", "She’ll get in touch with me after lunch.", "get in touch with me"),
      ("他到机场后再给你回消息", "He’ll text you back when he gets to the airport.", "text you back"),
      ("我吃完饭再给你打电话", "I’ll give you a call when I’m done eating.", "give you a call"),
      ("他们稍后会通知我", "They’ll let me know later.", "let me know"),
    ] {
      let items = await local.local(.init(input, from: .zh, to: .en))
      let item = try #require(items.first, "\(input)")
      #expect(item.text(.zh) == input && item.text(.en) == english, "\(input)")
      #expect(item.segments(.en).1 == focus)
      #expect(item.personal?.meaning != nil && item.reading(.en) != nil)
      #expect(item.text(.en, hidden: true) == english.replacingOccurrences(of: focus, with: "____"))
    }
  }

  @Test func unknownRemaindersAreExplicitlyVocabularyOnly() async throws {
    let local = engine
    for sentence in [
      "我开完会再给你回电话吗", "我开完会再给你回电话？", "我没给你回电话",
      "他说明天给你回电话", "我开完会再给你回电话或者发短信", "如果我开完会再给你回电话",
      "我开完会再给你回电话，但你不用等我", "我不给你回电话了", "我开完会再给自己回电话",
    ] {
      let request = LearningRequest(sentence, from: .zh, to: .en)
      #expect(FollowUp.match(request) == nil)
      let partial = try #require(await local.local(request).first)
      #expect(partial.personal?.kind == .word)
      #expect(partial.text(.zh) == "回电话" && partial.text(.en) == "call back")
      let json = try JSONEncoder().encode(Card(partial, from: .zh, to: .en))
      #expect(!String(decoding: json, as: UTF8.self).contains(sentence))
    }
    for lang in [Language.ko, .ja, .zh] {
      #expect(FollowUp.match(.init("我开完会再给你回电话", from: .zh, to: lang)) == nil)
    }
  }

  @Test @MainActor func phraseBecomesAPracticeCardOnlyAfterSaving() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = StudyStore(defaults: defaults)
    let input = LearningRequest("我开完会再给你回电话", from: .zh, to: .en)
    let item = try #require(await engine.local(input).first)
    #expect(item.reading(.en) == "/kɔl juː bæk/")
    #expect(item.teachingNote(.en).contains("代词"))
    #expect(store.cards.isEmpty && defaults.data(forKey: "cards") == nil)
    store.toggle(item)
    let card = try #require(store.existing(item))
    var quiz = RecallQuiz(item, from: .zh, to: .en)
    #expect(quiz.answer == "call you back")
    quiz.submit("call you back", mode: .spelling)
    #expect(quiz.solved)
    store.record(try #require(quiz.firstOutcome), for: card)
    let restored = StudyStore(defaults: defaults)
    let lesson = try #require(restored.cards.first?.lesson)
    #expect(restored.cards.first?.successes == 1)
    #expect(lesson.teachingNote(.en) == item.teachingNote(.en))
    #expect(lesson.reading(.en) == item.reading(.en))
    #expect(lesson.text(.en, hidden: true) == "I’ll ____ after the meeting.")
  }

  @Test func arrangementsKeepTimePlaceAndIntent() async throws {
    let local = engine
    for (text, english, focus) in [
      ("我们明天下午在公司见面", "We’re meeting at the office tomorrow afternoon.", "at the office"),
      (
        "我们今天早上在会议室开会吗？", "Do we have a meeting in the conference room this morning?",
        "in the conference room"
      ),
      ("我们明天在地铁站见吧", "Let’s meet at the subway station tomorrow.", "at the subway station"),
      ("我们今天晚上在机场见面？", "Are we meeting at the airport tonight?", "at the airport"),
      ("你明天下午有空吗", "Are you free tomorrow afternoon?", "Are you free"),
      ("你今天几点下班？", "What time do you get off work today?", "get off work"),
      ("我们后天几点见面", "What time are we meeting the day after tomorrow?", "What time"),
    ] {
      let item = try #require(await local.local(.init(text, from: .zh, to: .en)).first)
      #expect(item.text(.en) == english && item.segments(.en).1 == focus)
      #expect(item.reading(.en) != nil && item.personal?.meaning != nil)
    }
    for text in ["我们明天下午不在公司见面", "我们明天在公司见面再说", "我们明天在公司见吧？", "如果你今天有空吗", "我们今天在图书馆开会还是见面"] {
      #expect(EverydaySentence.arrangement(.init(text, from: .zh, to: .en)) == nil)
    }
  }

  @Test func followUpPracticeContrastsActionsWithoutChangingRecipient() {
    let options = FollowUp.alternatives(for: "call her back") ?? []
    #expect(Set(options.map(\.text)) == ["text her back", "email her", "let her know"])
    for clause in ["我下班", "我到家后", "等我开完会", "我吃完饭以后"] {
      #expect(FollowUp.canContinue(clause))
    }
    for clause in ["我还没下班", "我开完会不", "你说我开完会", "我开完会？", "我不想回电话"] {
      #expect(!FollowUp.canContinue(clause))
    }
  }

  @Test @MainActor func reviewThePhraseInTheCurrentSentenceWithoutSavingIt() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = StudyStore(defaults: defaults)
    let local = engine
    let old = try #require(await local.local(.init("我开完会再给你回电话", from: .zh, to: .en)).first)
    let fresh = try #require(await local.local(.init("我下班再给你回电话", from: .zh, to: .en)).first)
    let unrelated = try #require(await local.local(.init("我下班再给他回电话", from: .zh, to: .en)).first)
    store.toggle(old)
    let now = Date()
    #expect(store.reminder(for: fresh, includingRelated: false) == nil)
    #expect(store.reminder(for: unrelated, includingRelated: true) == nil)
    let prompt = try #require(store.reminder(for: fresh, includingRelated: true, at: now))
    #expect(prompt.related && !store.saved(fresh))
    var quiz = RecallQuiz(fresh, from: .zh, to: .en)
    #expect(quiz.lesson.text(.en, hidden: true) == "I’ll ____ after work.")
    quiz.submit("call you back", mode: .spelling)
    let outcome = try #require(quiz.firstOutcome)
    store.record(outcome, for: prompt, practicing: unrelated, now: now)
    #expect(store.cards.first?.history == nil)
    store.record(outcome, for: prompt, practicing: fresh, now: now)
    store.record(outcome, for: prompt, practicing: fresh, now: now)
    #expect(store.cards.count == 1 && store.cards.first?.history?.correct == 1)
    #expect(store.reminder(for: fresh, includingRelated: true, at: now) == nil)
    #expect(
      store.reminder(for: fresh, includingRelated: true, at: now.addingTimeInterval(86401))?.related
        == true)
    let data = try #require(defaults.data(forKey: "cards"))
    #expect(!String(decoding: data, as: UTF8.self).contains("下班"))
    #expect(
      store.record(.missed, for: prompt, practicing: fresh, now: now.addingTimeInterval(86401))
        == nil)
    #expect(store.existing(old)?.successes == 1)
  }

  @Test @MainActor func samePhraseRequiresVerifiedMeaningAndRespectsExactSchedule() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = StudyStore(defaults: defaults)
    let local = engine
    let old = try #require(await local.local(.init("我们明天在公司见面", from: .zh, to: .en)).first)
    let new = try #require(await local.local(.init("我们今天下午在公司开会", from: .zh, to: .en)).first)
    let edited = PersonalLesson(
      original: "上次的自定义表达", translated: "Meet at the office.", focus: "at the office",
      meaning: "在公司", reading: nil, kind: .edited)
    store.toggle(Lesson(personal: edited, from: .zh, to: .en))
    #expect(store.reminder(for: new, includingRelated: true) == nil)
    store.toggle(old)
    let related = try #require(store.reminder(for: new, includingRelated: true))
    store.target = .ko
    #expect(store.reminder(for: new, includingRelated: true) == nil)
    store.target = .en
    store.toggle(new)
    let exact = try #require(store.reminder(for: new, includingRelated: true))
    #expect(!exact.related)
    store.record(.correct, for: related, practicing: new)
    #expect(store.existing(old)?.history == nil)
    store.record(.correct, for: exact, practicing: new)
    #expect(store.reminder(for: new, includingRelated: true) == nil)
    #expect(store.existing(old)?.history == nil)
  }
}
