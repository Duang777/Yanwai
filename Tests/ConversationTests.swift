import Foundation
import Testing

@testable import YanwaiCore

@MainActor
struct ConversationTests {
  private static func resource(_ path: String) -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    return (try? Data(contentsOf: root.appendingPathComponent(path))) ?? Data()
  }
  private static let context = Conversation(
    tsv: String(decoding: resource("Keyboard/Context.tsv"), as: UTF8.self))
  private static let dictionary = Pinyin(
    tsv: String(decoding: resource("Resources/Pinyin.tsv"), as: UTF8.self))
  private static let shortcuts = Pinyin(
    tsv: String(decoding: resource("Keyboard/PinyinShortcuts.tsv"), as: UTF8.self))
  private static let index = KeypadIndex(data: resource("Keyboard/Keypad.tsv"))

  private func session(_ run: (InputSession, UserDefaults) throws -> Void) throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let typing = InputSession(
      defaults: defaults, conversation: Self.context, keypadIndex: Self.index,
      shortcutsDictionary: Self.shortcuts, dictionary: { Self.dictionary })
    try run(typing, defaults)
  }

  @Test func completeSentenceOnBothLayouts() throws {
    try session { typing, _ in
      for (roman, expected) in [
        ("mingtianshangwujiudianzaigongsikaihui", "明天上午九点在公司开会"),
        ("womenjintianwanshangyiqiquchifanba", "我们今天晚上一起去吃饭吧"),
        ("wozaijiudiandengni", "我在酒店等你"),
        ("wozaiditiezhanmenkoudengni", "我在地铁站门口等你"),
        ("wozhengzaikaihuiwandianhuifuni", "我正在开会晚点回复你"),
        ("womingtianxiawuxianghepengyouyiqiqubowuguankanzhan", "我明天下午想和朋友一起去博物馆看展"),
      ] {
        for input in [roman, KeypadIndex.code(roman)] {
          for letter in input { typing.type(String(letter), composing: true) }
          #expect(
            typing.choices.first == Candidate(text: expected, consumed: input.count), "\(input)")
          #expect(typing.sentence?.text == expected)
          #expect(typing.choices.count == Set(typing.choices.map(\.text)).count)
          #expect(typing.predictions.isEmpty)
          typing.clear()
        }
      }
    }
  }

  @Test func longDraftSurvivesTheOldLimitAndStopsAtTheNewOne() throws {
    try session { typing, _ in
      let input = String(repeating: "nihao", count: 32)
      for key in [input, KeypadIndex.code(input)] {
        typing.clear()
        typing.type(key, composing: true)
        typing.type("x", composing: true)
        #expect(typing.pinyin == key)
        #expect(typing.choices.first?.consumed == 160)
        typing.backspace()
        #expect(typing.pinyin.count == 159)
      }
    }
  }

  @Test func activityFragmentsAreNotUsedForNegativeSentences() async {
    let engine = LearningEngine(url: nil)
    let fragment = await engine.local(.init("我想", from: .zh, to: .en))
    #expect(fragment.first?.text(.en) == "I want…")
    let phrase = await engine.local(.init("我想去博物馆看展", from: .zh, to: .en))
    #expect(phrase.first?.text(.en) == "I want to go to the museum to see an exhibition.")
    #expect(EverydaySentence.match(.init("我不想去博物馆看展", from: .zh, to: .en)) == nil)
  }

  @Test func editTimeAndRejectInvalidOrStaleEdits() throws {
    try session { typing, _ in
      var commits = [String]()
      typing.insert = { commits.append($0) }
      typing.type("mingtianshangwujiudianzaigongsikaihui", composing: true)
      let version = typing.revision
      var parts = try #require(typing.sentence?.parts)
      let clock = try #require(parts.firstIndex { $0.text == "九点" })
      #expect(typing.alternatives(for: parts[clock]).contains("酒店"))
      parts[clock].text = "任意文本"
      typing.confirmSentence(parts, at: version)
      parts[clock].text = "十点"
      typing.confirmSentence(parts, at: version - 1)
      #expect(commits.isEmpty)
      typing.confirmSentence(parts, at: version)
      typing.confirmSentence(parts, at: version)
      #expect(commits == ["明天上午十点在公司开会"])
      #expect(typing.sentence == nil && typing.pinyin.isEmpty)
    }
  }

  @Test func contextResolvesHomophonesButNotAcrossFields() throws {
    try session { typing, _ in
      for prefix in ["上午", "我在"] {
        typing.clear()
        typing.type(prefix, composing: false)
        typing.type("jiudian", composing: true)
        #expect(typing.choices.first?.text == (prefix == "上午" ? "九点" : "酒店"))
      }
      typing.clear()
      typing.type("jiudian", composing: true)
      #expect(typing.choices.first?.text == "酒店")
      typing.clear()
      typing.type("上午", composing: false)
      typing.paused = true
      typing.type("jiudian", composing: true)
      #expect(typing.choices.first?.text == "酒店")
    }
  }

  @Test func suffixEditingAndPartialSelection() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      let key = "mingtianshangwujiudian"
      typing.type(key + "z", composing: true)
      let partial = try #require(typing.choices.first)
      #expect(partial.text == "明天上午九点" && partial.consumed == key.count)
      typing.select(partial)
      #expect(host == "明天上午九点" && typing.pinyin == "z")
      typing.cancelComposition()
      typing.clear()
      typing.type(key, composing: true)
      for _ in 0..<7 { typing.backspace() }
      typing.type("shidian", composing: true)
      #expect(typing.sentence?.text == "明天上午十点")
    }
  }

  @Test func continuationsChainAndRequireCurrentMatchingHost() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.type("我想", composing: false)
      let version = typing.revision
      typing.predict("无关", at: version)
      #expect(host == "我想" && typing.predictions.first == "去")
      typing.predict("去", at: version)
      #expect(typing.predictions.contains("博物馆"))
      typing.predict("博物馆", at: version)
      #expect(host == "我想去")
      typing.predict("博物馆", at: typing.revision)
      #expect(host == "我想去博物馆")
      host = "不同的输入框"
      typing.predict("看展", at: typing.revision)
      #expect(host == "不同的输入框")
      typing.clear()
      #expect(typing.predictions.isEmpty)
    }
  }

  @Test func personalPhrasesOptInAndSafetyBoundaries() throws {
    try session { typing, defaults in
      typing.type("项目周报发到邮箱", composing: false)
      typing.pin(typing.recent, at: typing.revision)
      typing.clear()
      typing.type("项目", composing: false)
      #expect(!typing.predictions.contains("周报发到邮箱"))
      typing.personalSuggestions = true
      #expect(typing.predictions.first == "周报发到邮箱")
      typing.predictionsEnabled = false
      #expect(typing.predictions.isEmpty)
      #expect(!InputSession(defaults: defaults).predictionsEnabled)
      typing.predictionsEnabled = true
      for value in ["验证码123我想", "abc@我想", "https://我想", "我想。"] {
        typing.clear()
        typing.type(value, composing: false)
        #expect(typing.predictions.isEmpty)
      }
      typing.clear(restricted: true)
      typing.type("我想", composing: false)
      #expect(typing.predictions.isEmpty)
    }
  }

  @Test func englishCompletionsRespectBoundaries() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.type("Thank", composing: false)
      typing.predict("you", at: typing.revision)
      typing.type(" ", composing: false)
      typing.predict("so much", at: typing.revision)
      #expect(host == "Thank you so much")
      #expect(Self.context.next("candy", personal: []).isEmpty)
    }
  }
}
