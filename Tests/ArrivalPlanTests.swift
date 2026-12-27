import Foundation
import Testing

@testable import YanwaiCore

extension ConversationTests {
  private var arrivalEngine: LearningEngine {
    LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
  }

  private func draftArrival(_ keys: String, in typing: InputSession, numeric: Bool) {
    for letter in numeric ? KeypadIndex.code(keys) : keys {
      typing.type(String(letter), composing: true)
      if typing.pinyin.count == 4 { typing.toggleCompact() }
    }
  }

  @Test func arrivalLessonsFollowTheConfirmedSentenceAcrossBothLayouts() async throws {
    let engine = arrivalEngine
    var requests = [LearningRequest]()
    try session { typing, _ in
      var inserts = [String]()
      typing.insert = { inserts.append($0) }
      for numeric in [true, false] {
        for separator in [nil, "", "，", ","] as [String?] {
          typing.clear()
          inserts = []
          if let separator {
            draftArrival("whzls", in: typing, numeric: numeric)
            #expect(typing.choices.first?.text == "我还在路上")
            if separator.isEmpty {
              typing.space()
            } else {
              typing.type(separator, composing: false)
            }
            #expect(typing.predictions.contains("可能会晚到十分钟"))
            let prior = typing.revision
            draftArrival("knhwdsfz", in: typing, numeric: numeric)
            #expect(inserts == ["我还在路上" + separator])
            #expect(typing.localRequest(at: prior, from: .zh, to: .en) == nil)
          } else {
            draftArrival("whzlsknhwdsfz", in: typing, numeric: numeric)
            #expect(inserts.isEmpty)
          }
          #expect(typing.repairQuery() == nil && typing.suggestions(from: .zh).isEmpty)
          typing.space()
          let expected = "我还在路上" + (separator ?? "") + "可能会晚到十分钟"
          #expect(typing.recent == expected && inserts.joined() == expected)
          #expect(!typing.predictions.contains("就到"))
          #expect(typing.translationInput(at: typing.revision) == nil)
          let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
          #expect(request.text == expected)
          requests.append(request)
        }
      }
    }
    for request in requests {
      let item = try #require(await engine.local(request, deferVocabulary: true).first)
      #expect(item.text(.en) == "I’m still on my way. I might be ten minutes late.")
      #expect(item.segments(.en).1 == "ten minutes late" && item.personal?.meaning == "晚到十分钟")
      #expect(item.reading(.en) != nil && item.personal?.isVerifiedPattern == true)
    }
  }

  @Test func arrivalTimeAndLatenessRemainDistinctWhenReselecting() async throws {
    let engine = arrivalEngine
    var requests = [LearningRequest]()
    try session { typing, _ in
      var host = "🕒 "
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      let prefix = "我们今天九点见面。我还在路上，"
      typing.type(prefix, composing: false)
      let delay = "可能会晚到十分钟"
      #expect(typing.predictions.contains(delay))
      #expect(host == "🕒 " + prefix)
      let before = typing.revision
      typing.predict(delay, at: before)
      #expect(host == "🕒 " + prefix + delay)
      let receipt = try #require(typing.review)
      #expect(receipt.isContinuation)
      let five = try #require(receipt.alternatives.first { $0.text == "可能会晚到五分钟" })
      let eta = try #require(receipt.alternatives.first { $0.text == "十分钟后到" })
      #expect(receipt.englishFocus(for: five) == "five minutes late")
      #expect(receipt.englishFocus(for: eta) == "in ten minutes")
      requests.append(try #require(typing.localRequest(at: receipt.revision, from: .zh, to: .en)))
      #expect(typing.revise(eta, at: receipt.revision) == .applied)
      #expect(host == "🕒 " + prefix + eta.text)
      #expect(typing.localRequest(at: receipt.revision, from: .zh, to: .en) == nil)
      #expect(typing.revise(five, at: receipt.revision) == .stale)
      requests.append(try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
      typing.clear()
      typing.type("我还在路上，可能会晚到", composing: false)
      #expect(typing.predictions.first == "十分钟")
      typing.predict("十分钟", at: typing.revision)
      let duration = try #require(typing.review)
      let fifteen = try #require(duration.alternatives.first { $0.text == "十五分钟" })
      #expect(typing.revise(fifteen, at: duration.revision) == .applied)
      #expect(typing.recent == "我还在路上，可能会晚到十五分钟")
      requests.append(try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
    }
    for (request, answer) in zip(
      requests,
      [
        ("I’m still on my way. I might be ten minutes late.", "ten minutes late"),
        ("I’m still on my way. I’ll be there in ten minutes.", "in ten minutes"),
        ("I’m still on my way. I might be fifteen minutes late.", "fifteen minutes late"),
      ])
    {
      let item = try #require(await engine.local(request).first)
      #expect(item.text(.en) == answer.0 && item.segments(.en).1 == answer.1)
    }
  }

  @Test func arrivalShortcutsOnlyAppendOnExplicitConfirmation() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      for key in ["knh", KeypadIndex.code("knh")] {
        typing.clear()
        host = ""
        typing.type("我还在路上，", composing: false)
        let old = typing.revision
        typing.type(key, composing: true)
        let phrase = "可能会晚到十分钟"
        #expect(typing.keyedPredictions.contains(phrase))
        typing.acceptKeyedPrediction(phrase, at: old)
        #expect(host == "我还在路上，")
        typing.acceptKeyedPrediction(phrase, at: typing.revision)
        #expect(host == "我还在路上，" + phrase)
        let receipt = try #require(typing.review)
        #expect(typing.revise(nil, at: receipt.revision) == .applied)
        #expect(host == "我还在路上，" && typing.pinyin == key)
        typing.space()
        #expect(host != "我还在路上，" + phrase)
      }
      typing.clear()
      typing.type("我在路上了，", composing: false)
      let prior = typing.revision
      host = "另一个输入框"
      typing.predict("可能会晚到五分钟", at: prior)
      #expect(host == "另一个输入框")
      typing.clear()
      typing.predict("可能会晚到五分钟", at: prior)
      #expect(host == "另一个输入框")
    }
  }

  @Test func arrivalDurationChangesRemainLocalAndUndoable() throws {
    try session { typing, _ in
      for numeric in [true, false] {
        for (keys, original, alternate, focus) in [
          ("sfz", "十分钟", "三分钟", "three minutes late"),
          ("ssfz", "三十分钟", "四十分钟", "forty minutes late"),
        ] {
          typing.clear()
          draftArrival("whzlsknhwd" + keys, in: typing, numeric: numeric)
          let option = try #require(typing.compactShortcuts.first { $0.text == alternate })
          let before = typing.revision
          typing.replaceCompact(option, at: before)
          #expect(typing.choices.first?.text == "我还在路上可能会晚到" + alternate)
          typing.undoCompactChange(at: typing.revision)
          typing.replaceCompact(option, at: before)
          #expect(typing.choices.first?.text == "我还在路上可能会晚到" + original)
          typing.replaceCompact(option, at: typing.revision)
          typing.space()
          let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
          #expect(EnglishPattern.match(request)?.focus == focus)
        }
      }
    }
  }

  @Test func unrelatedAndUnsafeArrivalTextCannotProduceEstimates() async throws {
    let engine = arrivalEngine
    for text in [
      "他说我还在路上，可能会晚到十分钟", "我可能不会晚到五分钟", "我还在路上，我不会迟到",
      "我不会迟到十分钟", "我还在路上，可能会晚到几分钟", "我可能会晚到十一分钟",
      "我还在路上，可能会晚到10分钟", "我还在路上，可能会晚到十分钟吗", "我可能会晚到十分钟？",
      "我可能会晚到十分钟还是半小时", "我还在路上，可能会晚到十分钟后到", "我已经迟到十分钟了",
    ] {
      let request = LearningRequest(text, from: .zh, to: .en)
      #expect(EnglishPattern.match(request) == nil)
      let lessons = await engine.local(request)
      #expect(lessons.allSatisfy { $0.personal?.kind == .word })
    }
    try session { typing, _ in
      for (text, english) in [
        ("我快到了", "I’m almost there."), ("我迟到了", "I’m late."), ("我在路上了", "I’m on my way."),
      ] {
        typing.clear()
        typing.type(text, composing: false)
        #expect(typing.suggestions(from: .zh).first?.text(.en) == english)
      }
      for prefix in [
        "验证码。", "密码。", "123。", "a@b。", "https://test。", String(repeating: "甲", count: 81) + "。",
      ] {
        typing.clear()
        typing.type(prefix + "我还在路上，", composing: false)
        #expect(typing.predictions.isEmpty)
        typing.type("可能会晚到十分钟", composing: false)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
      for text in ["他说，我还在路上", "她还在路上", "我快到了", "我不会晚到", "我迟到了"] {
        typing.clear()
        typing.type(text, composing: false)
        #expect(!typing.predictions.contains("可能会晚到十分钟"))
      }
      typing.clear()
      typing.type("我还在路上，", composing: false)
      typing.paused = true
      #expect(typing.predictions.isEmpty)
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("我还在路上，可能会晚到十分钟", composing: false)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
  }

  @Test func arrivalReplayTeachesTheSelectedDurationAndSubject() async throws {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Tools/CompactArrivalReplay.tsv")
    let rows = try String(contentsOf: path, encoding: .utf8).split(separator: "\n")
    let answers = [
      ("I’m still on my way. I might be fifteen minutes late.", "fifteen minutes late"),
      ("We’re still on our way. We might be twenty minutes late.", "twenty minutes late"),
      ("I’m on my way. I might be three minutes late.", "three minutes late"),
      ("I’m still on my way. I’ll be five minutes late.", "five minutes late"),
      ("We’re already on our way. We might be thirty minutes late.", "thirty minutes late"),
      ("I’m still on my way. I’ll be half an hour late.", "half an hour late"),
      ("I might be fifteen minutes late.", "fifteen minutes late"),
      ("I’m on my way. I’ll be there in fifteen minutes.", "in fifteen minutes"),
      ("We’re on our way. We’ll be there in five minutes.", "in five minutes"),
      ("I’m still on my way. I’ll be there in three minutes.", "in three minutes"),
      ("I’m still on my way. I might be forty minutes late.", "forty minutes late"),
      ("I’m still on my way. I might be ten minutes late.", "ten minutes late"),
    ]
    try #require(answers.count == rows.count)
    let engine = arrivalEngine
    for numeric in [true, false] {
      var requests = [LearningRequest]()
      try session { typing, _ in
        typing.learnNineKeys = false
        var writes = [String]()
        typing.insert = { writes.append($0) }
        for row in rows {
          typing.clear()
          writes = []
          let fields = row.split(separator: "\t")
          let spelling = String(fields[0])
          let desired = String(fields[1])
          draftArrival(spelling, in: typing, numeric: numeric)
          let choice = try #require(typing.choices.prefix(3).first { $0.text == desired }, "\(row)")
          #expect(typing.pinyin.count == choice.consumed && writes.isEmpty)
          #expect(typing.repairQuery() == nil)
          typing.select(choice)
          #expect(writes == [desired])
          let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
          #expect(request.text == desired)
          requests.append(request)
        }
      }
      for (request, answer) in zip(requests, answers) {
        let item = try #require(await engine.local(request).first)
        #expect(item.text(.en) == answer.0 && item.segments(.en).1 == answer.1)
        #expect(item.personal?.isVerifiedPattern == true && item.reading(.en) != nil)
      }
    }
  }

  @Test func editingArrivalContextDoesNotJoinDifferentFieldsOrSentences() throws {
    try session { typing, _ in
      let raw = "我还在路上，可能会晚到十分钟"
      typing.type(raw, composing: false)
      let version = typing.revision
      typing.backspace()
      #expect(typing.localRequest(at: version, from: .zh, to: .en) == nil)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.type("钟。我们还在路上，二十分钟后到。", composing: false)
      let latest = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(latest.text == "我们还在路上，二十分钟后到。")
      #expect(
        EnglishPattern.match(latest)?.sentence
          == "We’re still on our way. We’ll be there in twenty minutes.")
      typing.clear()
      typing.type("我还在路上，", composing: false)
      let snapshot = typing.revision
      typing.clear()
      typing.type("可能会晚到十分钟", composing: false)
      #expect(typing.localRequest(at: snapshot, from: .zh, to: .en) == nil)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.clear()
      typing.type("我还在路上，", composing: false)
      typing.predictionsEnabled = false
      typing.type("knh", composing: true)
      #expect(typing.keyedPredictions.isEmpty)
    }
  }
}
