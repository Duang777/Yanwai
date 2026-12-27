import Foundation
import Testing

@testable import YanwaiCore

extension ConversationTests {
  private var phraseEngine: LearningEngine {
    LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
  }

  private func typePhrase(
    _ spelling: String, choosing text: String, numeric: Bool,
    in typing: InputSession
  ) throws {
    let before = typing.recent
    let keys = numeric ? KeypadIndex.code(spelling) : spelling
    for key in keys { typing.type(String(key), composing: true) }
    #expect(typing.recent == before)
    let live = try #require(
      typing.choices.first { $0.text == text && $0.consumed == keys.count },
      "\(spelling) \(typing.choices.prefix(4))")
    typing.select(live)
  }

  @Test func latestExpressionFollowsActionOrderAndFreeSegmentation() async throws {
    let engine = phraseEngine
    for reversed in [false, true] {
      let call = ("huidianhua", "回电话", "call back")
      let message = ("faxiaoxi", "发消息", "send a message")
      let first = reversed ? message : call
      let last = reversed ? call : message
      let head = ("wokaiwanhuixiangeini" + first.0, "我开完会先给你" + first.1)
      let tail = ("huijiazaigeita" + last.0, "回家再给她" + last.1)
      var requests = [LearningRequest]()
      for numeric in [true, false] {
        for parts in [
          [(head.0 + tail.0, head.1 + tail.1)], [head, ("", "，"), tail],
          [
            ("wokaiwanhui", "我开完会"), ("xiangeini", "先给你"), (first.0, first.1), ("", "，"),
            ("huijia", "回家"), ("zaigeita", "再给她"), (last.0, last.1),
          ],
        ] {
          try session { typing, _ in
            var writes = [String]()
            typing.insert = { writes.append($0) }
            for (spelling, text) in parts {
              if spelling.isEmpty {
                typing.type(text, composing: false)
              } else {
                try typePhrase(spelling, choosing: text, numeric: numeric, in: typing)
              }
            }
            #expect(writes == parts.map { $0.1 })
            let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
            #expect(typing.suggestions(from: .zh).isEmpty)
            #expect(request.text == writes.joined() && typing.choices.isEmpty)
            requests.append(request)
          }
        }
      }
      for request in requests {
        let items = await engine.local(request)
        #expect(items.map { $0.text(.zh) } == [last.1, first.1, "开完会"])
        #expect(items.map { $0.text(.en) } == [last.2, first.2, "finish a meeting"])
        #expect(items.allSatisfy { $0.personal?.kind == .word && $0.reading(.en) != nil })
      }
    }
  }

  @Test func changingTheLastActionDropsTheOldLessonAndPreservesTheHost() async throws {
    let engine = phraseEngine
    for numeric in [true, false] {
      var inputs = [LearningRequest]()
      try session { typing, _ in
        var host = "🌙"
        typing.insert = { host += $0 }
        typing.delete = { host.removeLast() }
        typing.matchesHost = { host.hasSuffix($0) }
        typing.endContextLength = { host.utf16.count }
        let earlier = "我开完会先给你回电话，回家再给她"
        typing.type(earlier, composing: false)
        try typePhrase("faxiaoxi", choosing: "发消息", numeric: numeric, in: typing)
        let old = typing.revision
        inputs.append(try #require(typing.localRequest(at: old, from: .zh, to: .en)))
        #expect(typing.revise(nil, at: old) == .applied)
        #expect(host == "🌙" + earlier)
        #expect(typing.localRequest(at: old, from: .zh, to: .en) == nil)
        typing.cancelComposition()
        try typePhrase("huixiaoxi", choosing: "回消息", numeric: numeric, in: typing)
        #expect(host == "🌙" + earlier + "回消息")
        inputs.append(try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
        typing.clear()
        #expect(typing.localRequest(at: old, from: .zh, to: .en) == nil)
      }
      let stale = Task { await engine.local(inputs[0], deferVocabulary: true) }
      stale.cancel()
      #expect(await stale.value.isEmpty)
      let fresh = await engine.local(inputs[1])
      #expect(fresh.map { $0.text(.en) } == ["text back", "call back", "finish a meeting"])
    }
  }

  @Test func reselectingAContactVerbRefreshesTheWindowOfExpressions() async throws {
    let engine = phraseEngine
    for numeric in [true, false] {
      var requests = [LearningRequest]()
      try session { typing, _ in
        let prefix = "我打电话跟同事确认，回家再给她"
        var host = ""
        typing.insert = { host += $0 }
        typing.delete = { host.removeLast() }
        typing.matchesHost = { host.hasSuffix($0) }
        typing.endContextLength = { host.utf16.count }
        typing.type(prefix, composing: false)
        try typePhrase("huixiaoxi", choosing: numeric ? "会战一" : "会消息", numeric: numeric, in: typing)
        let receipt = try #require(typing.review)
        let action = try #require(receipt.alternatives.first { $0.text == "回消息" })
        #expect(typing.revise(action, at: receipt.revision) == .applied)
        #expect(typing.localRequest(at: receipt.revision, from: .zh, to: .en) == nil)
        #expect(host == prefix + "回消息")
        requests.append(try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
      }
      let items = await engine.local(try #require(requests.first), deferVocabulary: true)
      #expect(items.first?.text(.en) == "text back")
      #expect(items.contains { $0.text(.en) == "make a call" })
      #expect(!items.contains { $0.text(.zh) == "消息" })
    }
  }

  @Test func newerDictionaryWordsCanFollowAnEarlierPhrase() async throws {
    let engine = phraseEngine
    for (input, term, gloss) in [
      ("我打电话问完以后要去博物馆", "博物馆", "museum"),
      ("我先回消息，路过图书馆", "图书馆", "library"),
      ("开完会别忘了帮我拿钥匙", "钥匙", "key"),
      ("挂了电话再给同事发邮件", "发邮件", "send an email"),
      ("我先打电话再坐地铁", "地铁", "subway"),
    ] {
      let items = await engine.local(.init(input, from: .zh, to: .en))
      let latest = try #require(items.first)
      #expect(latest.text(.zh) == term && latest.text(.en) == gloss)
      #expect(latest.reading(.en) != nil)
      #expect(items.allSatisfy { $0.personal?.kind == .word && input.contains($0.text(.zh)) })
      #expect(items.count >= 2 && items.count <= 6)
    }
    let many = String(repeating: "回电话，发消息，", count: 12) + "开完会再回电话"
    let distinct = await engine.local(.init(many, from: .zh, to: .en))
    #expect(distinct.map { $0.text(.zh) } == ["回电话", "开完会", "发消息"])
    let synonyms = await engine.local(.init("发消息，回电话，再发个消息", from: .zh, to: .en))
    #expect(synonyms.map { $0.text(.zh) } == ["发个消息", "回电话"])
    let long = "机场同事雨伞钥匙咖啡周末超市地铁图书馆办公室健身房博物馆回消息"
    let latest = await engine.local(.init(long, from: .zh, to: .en))
    #expect(latest.count == 6 && latest.first?.text(.zh) == "回消息")
    #expect(latest.contains { $0.text(.zh) == "博物馆" })
  }

  @Test func localWordsNeverImplyAnAffirmativeSentenceOrCrossBoundaries() async throws {
    let engine = phraseEngine
    for input in ["他说我开完会要打电话，随后发消息", "我没打电话，也不想发消息", "我先打电话再发消息吗？"] {
      let items = await engine.local(.init(input, from: .zh, to: .en))
      #expect(items.first?.text(.en) == "send a message")
      #expect(items.allSatisfy { $0.personal?.kind == .word })
      #expect(!items.contains { $0.text(.zh) == "电话" || $0.text(.zh) == "消息" })
    }
    for stop in ["。", "！", "?", "？", ".", "\n"] {
      let items = await engine.local(.init("我先给你回电话" + stop + "先开完会再发消息。", from: .zh, to: .en))
      #expect(items.map { $0.text(.zh) } == ["发消息", "开完会"])
    }
    let complete = await engine.local(.init("先发消息。我开完会再给你回电话", from: .zh, to: .en))
    #expect(complete.count == 1 && complete.first?.personal?.kind == .pattern)
    #expect(complete.first?.text(.en) == "I’ll call you back after the meeting.")
    #expect(await engine.local(.init("密码。开完会再发消息", from: .zh, to: .en)).isEmpty)
    #expect(await engine.local(.init("开完会再发消息", from: .zh, to: .ja)).isEmpty)
    try session { typing, _ in
      for prefix in ["验证码。", "账号", "123。", "https://example.com。", "x@y。"] {
        typing.clear()
        typing.type(prefix + "我先回电话再发消息", composing: false)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
      typing.paused = true
      typing.type("我先回电话再发消息", composing: false)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("开完会再发消息", composing: false)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
  }

  @Test func savingOneExpressionNeverCopiesItsNeighbors() async throws {
    let engine = phraseEngine
    let input = LearningRequest("我开完会先给你回电话，回家再给她发消息", from: .zh, to: .en)
    let options = await engine.local(input)
    let selected = try #require(options.first { $0.text(.zh) == "回电话" })
    try session { _, defaults in
      let store = StudyStore(defaults: defaults)
      #expect(store.cards.isEmpty)
      store.toggle(selected)
      let encoded = String(decoding: try #require(defaults.data(forKey: "cards")), as: UTF8.self)
      #expect(!encoded.contains("开完会") && !encoded.contains("发消息") && !encoded.contains("给你"))
      let restored = StudyStore(defaults: defaults)
      let choices = restored.personalized(options, for: input)
      #expect(choices.map { $0.text(.zh) } == ["发消息", "回电话", "开完会"])
      #expect(restored.cards.count == 1 && restored.saved(selected))
      #expect(restored.cards.first?.lesson?.text(.en) == "call back")
      #expect(restored.cards.first?.lesson?.reading(.en) != nil)
    }
  }
}
