import Foundation
import Testing

@testable import YanwaiCore

@MainActor
struct SessionTests {
  private func withSession(_ body: (InputSession, UserDefaults) throws -> Void) throws {
    let name = "YanwaiTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let dictionary = Pinyin(tsv: "wo\t我\nlai\t来\nba\t吧\n")
    try body(InputSession(defaults: defaults) { dictionary }, defaults)
  }

  @Test func composingPreviewsOnlyCompleteCandidatesWithoutEditingTheHost() throws {
    try withSession { session, _ in
      var host = ""
      session.insert = { host += $0 }
      for key in "wolaib" { session.type(String(key), composing: true) }
      #expect(session.suggestions(from: .zh).isEmpty)
      session.type("a", composing: true)
      let preview = session.suggestions(from: .zh)
      #expect(preview.map(\.id) == ["bill", "task", "first"])
      #expect(preview.first?.text(.en) == "It’s on me.")
      #expect(session.translationInput(at: session.revision) == nil)
      #expect(session.pinyin == "wolaiba")
      #expect(host.isEmpty)
      session.space()
      #expect(host == "我来吧")
      #expect(session.suggestions(from: .zh).map(\.id) == preview.map(\.id))
    }
  }

  @Test func previewsNeverCrossFieldOrPrivacyBoundaries() throws {
    try withSession { session, _ in
      session.paused = true
      session.type("wolaiba", composing: true)
      #expect(session.suggestions(from: .zh).isEmpty)
      session.paused = false
      session.clear(restricted: true)
      session.type("wolaiba", composing: true)
      #expect(session.suggestions(from: .zh).isEmpty)
      session.clear(restricted: false)
      #expect(session.pinyin.isEmpty)
      #expect(session.suggestions(from: .zh).isEmpty)
    }
  }

  @Test func latestClauseUpdatesWithoutDiscardingOriginalText() throws {
    try withSession { session, _ in
      session.type("你好，我来吧。", composing: false)
      #expect(session.suggestions(from: .zh).first?.id == "bill")
      #expect(session.recent == "你好，我来吧。")
      session.clear()
      session.type("All good. It's on me!", composing: false)
      #expect(session.suggestions(from: .en).map(\.id) == ["bill", "fault"])
      session.type(" Something else", composing: false)
      #expect(session.suggestions(from: .en).isEmpty)
    }
  }

  @Test func partialSelectionAndDeletion() throws {
    try withSession { session, _ in
      var host = ""
      session.insert = { host += $0 }
      session.delete = { host.removeLast() }
      for key in "wolai" { session.type(String(key), composing: true) }
      let prefix = try #require(session.choices.first { $0.text == "我" })
      session.select(prefix)
      #expect(host == "我")
      #expect(session.pinyin == "lai")
      session.select(prefix)
      #expect(host == "我")
      session.backspace()
      #expect(session.pinyin == "la")
      #expect(host == "我")
      session.type("i", composing: true)
      session.space()
      #expect(host == "我来")
      session.backspace()
      #expect(host == "我")
      #expect(session.recent == host)
    }
  }

  @Test func punctuationNeverDiscardsUnresolvedInput() throws {
    try withSession { session, _ in
      var host = ""
      session.insert = { host += $0 }
      for key in "wol" { session.type(String(key), composing: true) }
      session.type("。", composing: false)
      #expect(host == "wol。")
      for key in "wolai" { session.type(String(key), composing: true) }
      session.type("！", composing: false)
      #expect(host == "wol。我来！")
      session.confirmLiteral()
      #expect(session.recent.isEmpty)
    }
  }

  @Test func switchingFieldsAndPausingDiscardLearningState() throws {
    try withSession { session, defaults in
      var host = ""
      session.insert = { host += $0 }
      session.type("hi", composing: false)
      let request = session.revision
      session.paused = true
      #expect(InputSession(defaults: defaults).paused)
      session.type("secret", composing: false)
      #expect(session.recent.isEmpty)
      #expect(session.translationInput(at: request) == nil)
      session.paused = false
      session.type("wo", composing: true)
      session.clear(restricted: true)
      #expect(session.choices.isEmpty)
      session.type("private", composing: false)
      #expect(session.recent.isEmpty)
      #expect(host == "hisecretprivate")
      session.clear(restricted: false)
      session.type("hi", composing: false)
      #expect(session.translationInput(at: request) == nil)
      #expect(session.translationInput(at: session.revision) == "hi")
    }
  }

  @Test func staleResultsAndSensitiveInputs() throws {
    try withSession { session, _ in
      session.type("hello", composing: false)
      let revision = session.revision
      session.backspace()
      session.type("o", composing: false)
      #expect(session.translationInput(at: revision) == nil)
      session.type("n", composing: true)
      #expect(session.translationInput(at: session.revision) == nil)
      for text in ["a@b", "https://example.org", "123456", "二号 ２", "   "] {
        session.clear()
        session.type(text, composing: false)
        #expect(session.translationInput(at: session.revision) == nil)
      }
      session.clear()
      session.type(String(repeating: "我", count: 100), composing: false)
      #expect(session.recent.count == 80)
    }
  }

  @Test func preferencesAndCardsAreScopedToDirectionAndSense() throws {
    try withSession { _, defaults in
      let store = StudyStore(defaults: defaults)
      store.target = .ja
      store.toggle(Lesson.all[0])
      store.toggle(Lesson.all[1])
      store.source = .en
      #expect(store.target == .zh)
      store.target = .ko
      #expect(!store.saved(Lesson.all[0]))
      let restored = StudyStore(defaults: defaults)
      #expect(restored.source == .en)
      #expect(restored.target == .ko)
      restored.source = .zh
      #expect(restored.target == .ja)
      #expect(restored.cards.count == 2)
      restored.toggle(Lesson.all[0])
      #expect(!restored.saved(Lesson.all[0]))
      #expect(restored.saved(Lesson.all[1]))
    }
  }

  @Test func invalidPersistentDataCannotCrashReview() throws {
    try withSession { _, defaults in
      defaults.set("ko", forKey: "source")
      defaults.set(["zh-Hans": "zh-Hans"], forKey: "targets")
      var card = Card(Lesson.all[0], from: .zh, to: .en)
      card.successes = -1
      let invalid = Card(Lesson.all[1], from: .zh, to: .zh)
      defaults.set(try JSONEncoder().encode([card, card, invalid]), forKey: "cards")
      let store = StudyStore(defaults: defaults)
      #expect(store.cards.count == 1)
      #expect(store.source == .zh && store.target == .en)
      store.review(card, recalled: true)
      #expect(store.cards.first?.successes == 1)
    }
  }
}
