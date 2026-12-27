import Foundation
import Testing

@testable import YanwaiCore

extension ConversationTests {
  /// Only in-memory callbacks. A field or cursor change makes the host
  /// unverifiable, just as the extension's endContextLength closure does.
  @MainActor private final class QuestionHost {
    var text = "🌙 "
    var writes: [String] = []
    var removed = ""
    var selected = false
    var sameField = true
    var atEnd = true
    var interruptAfterDelete = false

    init(_ session: InputSession) {
      session.insert = {
        self.text += $0
        self.writes.append($0)
      }
      session.delete = {
        self.removed.append(self.text.removeLast())
        if self.interruptAfterDelete { self.sameField = false }
      }
      session.endContextLength = {
        self.sameField && !self.selected && self.atEnd ? self.text.utf16.count : nil
      }
      session.matchesHost = { self.text.hasSuffix($0) }
    }
  }

  private func composeQuestion(_ key: String, numeric: Bool, in typing: InputSession) {
    for ch in numeric ? KeypadIndex.code(key) : key {
      typing.type(String(ch), composing: true)
      if typing.pinyin.count == 4 { typing.toggleCompact() }
    }
  }

  @Test func questionReviewKeepsOneMarkAndOnlyReplacesTheNecessarySuffix() async throws {
    let engine = LearningEngine(url: nil)
    for (key, numeric, original, replacement, initialFocus, finalFocus, english) in [
      (
        "nhtxwldjm", true, "你后天下午两点见面", "你后天下午几点见面", "at two", "What time",
        "What time are you meeting in the afternoon the day after tomorrow?"
      ),
      (
        "njtxwldjm", true, "你今天下午两点见面", "你今天下午几点见面", "at two", "What time",
        "What time are you meeting this afternoon?"
      ),
      (
        "nhtswjdkh", true, "你后天上午几点开会", "你后天上午九点开会", "What time", "at nine",
        "Is your meeting at nine in the morning the day after tomorrow?"
      ),
      (
        "nhtswjdjm", false, "你后天上午几点见面", "你后天上午九点见面", "What time", "at nine",
        "Are you meeting at nine in the morning the day after tomorrow?"
      ),
    ] {
      var requests = [LearningRequest]()
      for direct in [true, false] {
        for mark in ["？", "?"] {
          try session { typing, _ in
            typing.learnNineKeys = true
            let host = QuestionHost(typing)
            let prior = "我快到了。"
            typing.type(prior, composing: false)
            composeQuestion(key, numeric: numeric, in: typing)
            #expect(typing.canCommitCompactQuestion == numeric)
            #expect(typing.choices.first?.text == original)
            if !direct { typing.select(try #require(typing.choices.first)) }
            let earlier = typing.review
            let before = typing.revision
            typing.type(mark, composing: false)
            let review = try #require(typing.review)
            if direct {
              #expect(host.writes == [prior, original + mark])
              #expect(typing.habitCount == 0)
            } else {
              #expect(host.writes == [prior, original, mark])
              #expect(earlier?.expires == review.expires)
              #expect(typing.revise(nil, at: before) == .stale)
            }
            #expect(typing.localRequest(at: before, from: .zh, to: .en) == nil)
            #expect(host.text == "🌙 " + prior + original + mark)
            #expect(review.original == original + mark)
            #expect(review.appendingQuestionMark(mark) == nil)
            let choice = try #require(review.alternatives.first { $0.text == replacement })
            #expect(review.display(choice) == replacement + mark)
            #expect(review.englishFocus(for: choice) == finalFocus)
            requests.append(
              try #require(typing.localRequest(at: review.revision, from: .zh, to: .en)))
            #expect(typing.revise(choice, at: review.revision) == .applied)
            #expect(typing.revise(choice, at: review.revision) == .stale)
            #expect(typing.localRequest(at: review.revision, from: .zh, to: .en) == nil)
            #expect(host.text == "🌙 " + prior + replacement + mark)
            #expect(typing.recent == prior + replacement + mark)
            #expect(String(host.removed.reversed()) == String(original.suffix(4)) + mark)
            #expect(host.writes.last == String(replacement.suffix(4)) + mark)
            requests.append(
              try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
          }
        }
      }
      for (i, request) in requests.enumerated() {
        let item = try #require(await engine.local(request).first)
        #expect(item.personal?.original == request.text)
        #expect(item.segments(.en).1 == (i.isMultiple(of: 2) ? initialFocus : finalFocus))
        if !i.isMultiple(of: 2) { #expect(item.text(.en) == english) }
      }
    }
  }

  @Test func questionNeverRevivesAStaleOrUnsafeSelection() throws {
    enum Break: CaseIterable { case field, selected, cursor, suffix, timeout, pause, restricted }
    for afterMark in [false, true] {
      for change in Break.allCases {
        try session { typing, _ in
          let host = QuestionHost(typing)
          composeQuestion("nhtxwldjm", numeric: true, in: typing)
          typing.space()
          if afterMark { typing.type("？", composing: false) }
          let receipt = try #require(typing.review)
          #expect(receipt.appendingQuestionMark("？", at: receipt.expires) == nil)
          switch change {
          case .field: host.sameField = false
          case .selected: host.selected = true
          case .cursor: host.atEnd = false
          case .suffix: host.text = String(host.text.dropLast()) + "甲"
          case .timeout: typing.expireReview(at: receipt.revision)
          case .pause: typing.paused = true
          case .restricted: typing.clear(restricted: true)
          }
          if !afterMark { typing.type("？", composing: false) }
          let unchanged = host.text
          let choice = try #require(receipt.alternatives.first)
          #expect(typing.revise(choice, at: receipt.revision) == .stale)
          #expect(typing.review == nil && host.removed.isEmpty && host.text == unchanged)
        }
      }
    }
  }

  @Test func questionStopsOnInterruptionAndExcludesPrivateDrafts() throws {
    try session { typing, _ in
      let host = QuestionHost(typing)
      typing.type("验证码", composing: false)
      composeQuestion("nhtxwldjm", numeric: true, in: typing)
      typing.type("？", composing: false)
      #expect(
        typing.review == nil && typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.clear()
      composeQuestion("nhtxwldjm", numeric: true, in: typing)
      typing.type("？", composing: false)
      let receipt = try #require(typing.review)
      host.interruptAfterDelete = true
      let choice = try #require(receipt.alternatives.first)
      #expect(typing.revise(choice, at: receipt.revision) == .interrupted)
      #expect(host.removed == "？" && host.writes.count == 3 && typing.review == nil)
    }
  }

  @Test func onlyTheDeliberateReselectionTeachesTheCleanCode() throws {
    try session { typing, defaults in
      let host = QuestionHost(typing)
      typing.learnNineKeys = true
      let key = "nhtxwldjm"
      for i in 0..<4 {
        typing.clear()
        composeQuestion(key, numeric: true, in: typing)
        #expect(typing.preferredNineKey == nil)
        if i == 3 { typing.select(try #require(typing.choices.first)) }
        typing.type("？", composing: false)
        if i < 2 {
          #expect(TypingHabits(defaults: defaults).count == 0)
          continue
        }
        let receipt = try #require(typing.review)
        let choice = try #require(receipt.alternatives.first { $0.text == "你后天下午几点见面" })
        #expect(typing.revise(choice, at: receipt.revision) == .applied)
      }
      typing.clear()
      composeQuestion(key, numeric: true, in: typing)
      #expect(typing.preferredNineKey?.text == "你后天下午几点见面")
      typing.type("？", composing: false)
      #expect(host.text.hasSuffix("你后天下午几点见面？"))
      #expect(typing.revise(nil, at: typing.revision) == .applied)
      #expect(typing.pinyin == KeypadIndex.code(key) && typing.compactMode)
      #expect(host.text.filter { $0 == "？" }.count == 4)
    }
  }
}
