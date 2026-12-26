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

  @Test func editsSharingTheSameEndingRemainReachable() throws {
    try session { typing, _ in
      let roman = "womenmingtianqidianbanqichuang"
      let digits = KeypadIndex.code(roman)
      typing.type(digits, composing: true)
      #expect(typing.sentence?.text == "我们明天七点半起床")
      let item = try #require(typing.wordSwitches.first)
      let other = try #require(item.choices.first { $0.text == "四点半" })
      let ticket = typing.revision
      typing.switchWord(item, to: other, at: ticket - 1)
      #expect(typing.revision == ticket)
      typing.switchWord(item, to: other, at: ticket)
      #expect(typing.choices.first?.text == "我们明天四点半起床")
      #expect(!typing.choices.contains { $0.text.contains("七点半") })
      #expect(typing.pinyin == digits && typing.recent.isEmpty)
      typing.type(KeypadIndex.code("ba"), composing: true)
      #expect(typing.choices.first?.text == "我们明天四点半起床吧")
      typing.clear()
      typing.type(digits, composing: true)
      #expect(typing.choices.first?.text == "我们明天七点半起床")
    }
  }

  @Test func twoSwitchesPersistUntilTheirOwnInputChanges() throws {
    try session { typing, _ in
      typing.type(KeypadIndex.code("mingtianzaoshangjiudianban"), composing: true)
      #expect(typing.wordSwitches.count == 2)
      for target in ["晚上", "九点半"] {
        guard
          let item = typing.wordSwitches.first(where: {
            $0.choices.contains(where: { $0.text == target })
          }),
          let word = item.choices.first(where: { $0.text == target })
        else { continue }
        typing.switchWord(item, to: word, at: typing.revision)
      }
      #expect(typing.sentence?.text == "明天晚上九点半")
      for _ in 0..<"jiudianban".count { typing.backspace() }
      typing.type(KeypadIndex.code("sandian"), composing: true)
      #expect(typing.sentence?.text == "明天晚上三点")
      typing.clear()
      typing.type("mingtianzaoshangjiudianban", composing: true)
      #expect(typing.wordSwitches.isEmpty)
      typing.clear()
      typing.type("mingtianzaoshang" + KeypadIndex.code("jiudianban"), composing: true)
      #expect(!typing.wordSwitches.contains { $0.part.text == "早上" })
    }
  }

  @Test func timeWordsRemainLocalAndSensitiveNumbersNeverOfferSuggestions() throws {
    try session { typing, _ in
      typing.type("明天上午九点", composing: false)
      #expect(typing.predictions.contains("在公司"))
      #expect(typing.translationInput(at: typing.revision) == nil)
      for text in [
        "明天9点", "明天９点", "验证码九点", "密码九点", "一二三四点", "账号下午", "电话号十点", "a@b.com九点", "https://test/上午",
      ] {
        typing.clear()
        typing.type(text, composing: false)
        #expect(typing.predictions.isEmpty)
      }
    }
  }

  @Test func draftDoesNotTouchTheHostUntilConfirmed() throws {
    try session { typing, _ in
      var writes = [String]()
      typing.insert = { writes.append($0) }
      typing.matchesHost = { writes.joined().hasSuffix($0) }
      typing.type("明天", composing: false)
      var draft = try #require(typing.predictionDraft())
      draft.append(try #require(draft.options.first { $0.text == "上午九点" }))
      draft.append(try #require(draft.options.first { $0.text == "在公司开会" }))
      #expect(draft.suffix == "上午九点在公司开会")
      draft.undo()
      draft.append(try #require(draft.options.first { $0.text == "在会议室开会" }))
      #expect(writes == ["明天"])
      let committed = typing.commitPrediction(draft)
      let replayed = typing.commitPrediction(draft)
      #expect(committed && !replayed)
      #expect(writes == ["明天", "上午九点在会议室开会"])
    }
  }

  @Test func draftRejectsForgedSuggestionsAndContextChanges() throws {
    try session { typing, _ in
      typing.type("我想", composing: false)
      var draft = try #require(typing.predictionDraft())
      draft.append(.init(words: ["去"], text: "删除"))
      #expect(draft.steps.isEmpty)
      draft.append(try #require(draft.options.first { $0.text == "去" }))
      typing.matchesHost = { _ in false }
      let moved = typing.commitPrediction(draft)
      typing.matchesHost = { _ in true }
      typing.clear(restricted: true)
      let switched = typing.commitPrediction(draft)
      #expect(!moved && !switched && typing.predictionDraft() == nil)
    }
  }

  @Test func englishDraftAddsOnlyNecessarySpaces() throws {
    try session { typing, _ in
      typing.type("Thank ", composing: false)
      var draft = try #require(typing.predictionDraft())
      draft.append(try #require(draft.options.first { $0.text == "you so much" }))
      #expect(draft.suffix == "you so much")
      draft.undo()
      draft.undo()
      #expect(draft.suffix.isEmpty)
      typing.clear()
      typing.type("Can you", composing: false)
      let second = try #require(typing.predictionDraft())
      #expect(second.options.contains { $0.text == " help me" })
    }
  }

  @Test func weatherAndScheduleUseContext() throws {
    try session { typing, _ in
      for (roman, expected) in [
        ("ruguomingtianxiayuwomenjiubuqule", "如果明天下雨我们就不去了"),
        ("qingbawendangfadaowodeyouxiang", "请把文档发到我的邮箱"),
        ("womenxiawuliangdianbanzaihuiyishijian", "我们下午两点半在会议室见"),
        ("wohaizailushangkenenghuiwandao", "我还在路上可能会晚到"),
      ] {
        for spelling in [roman, KeypadIndex.code(roman)] {
          typing.clear()
          typing.type(spelling, composing: true)
          #expect(typing.choices.first?.text == expected)
        }
      }
    }
  }
  @Test func scheduleLessonsAreLocalAndRequireACompleteMatch() async throws {
    let engine = LearningEngine(url: nil)
    for target in [Language.en, .ja, .ko] {
      let phrases = await engine.local(.init("明天上午九点在会议室开会", from: .zh, to: target))
      let first = try #require(phrases.first)
      #expect(first.personal?.kind == .pattern)
      #expect(first.text(target).contains([Language.en: "at nine", .ja: "9時", .ko: "9시"][target]!))
    }
    for sentence in ["明天上午九点不开会", "明天上午九点开会吗？", "明天上午九点半开会？", "明天晚上十二点", "验证码九点", "明天九点打款"] {
      #expect(Schedule.match(.init(sentence, from: .zh, to: .en)) == nil)
    }
    try session { typing, _ in
      typing.type("我们明天七点半起床", composing: false)
      let ticket = typing.revision
      #expect(typing.translationInput(at: ticket) == nil)
      let request = try #require(typing.localRequest(at: ticket, from: .zh, to: .en))
      #expect(Schedule.match(request)?.sentence == "We’re getting up at seven thirty tomorrow.")
      typing.type("。", composing: false)
      #expect(typing.localRequest(at: ticket, from: .zh, to: .en) == nil)
      typing.paused = true
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
  }

  @Test func durationAndTravelHaveCompleteCandidates() throws {
    try session { typing, _ in
      for (text, target) in [
        ("nengbunengwanbangexiaoshi", "能不能晚半个小时"),
        ("woxiangmaiyizhangqushanghaidehuochepiao", "我想买一张去上海的火车票"),
        ("mingtianhuiyishijiandinghaolema", "明天会议时间定好了吗"),
      ] {
        for input in [text, KeypadIndex.code(text)] {
          typing.clear()
          typing.type(input, composing: true)
          #expect(typing.choices.first == Candidate(text: target, consumed: input.count))
        }
      }
    }
  }

  @Test func onlyExplicitLocalPairsChangeLaterPredictions() throws {
    try session { typing, defaults in
      typing.matchesHost = { _ in true }
      @MainActor func begin() {
        typing.clear()
        typing.type("我想去", composing: false)
      }
      begin()
      typing.predict("博物馆", at: typing.revision)
      #expect(typing.preferredPairCount == 0)
      typing.rememberPairs = true
      for _ in 0..<2 {
        begin()
        #expect(typing.predictions.first == "公园")
        typing.predict("博物馆", at: typing.revision)
      }
      begin()
      #expect(typing.predictions.first == "博物馆")
      #expect(typing.predictionDraft()?.options.first?.text == "博物馆")
      let stored = try #require(defaults.data(forKey: PredictionMemory.key))
      #expect(!String(decoding: stored, as: UTF8.self).contains("博物馆"))
      let restored = InputSession(defaults: defaults, conversation: Self.context)
      restored.type("我想去", composing: false)
      #expect(restored.predictions.first == "博物馆")
      restored.clear()
      restored.type("去", composing: false)
      #expect(restored.predictions.first == "公园")
      typing.rememberPairs = false
      #expect(typing.predictions.first == "公园")
      #expect(defaults.data(forKey: PredictionMemory.key) == nil)
    }
  }

  @Test func neverLearnFromStaleOrPrivateContexts() throws {
    try session { typing, defaults in
      typing.rememberPairs = true
      typing.type("我想去", composing: false)
      typing.predict("博物馆", at: typing.revision)
      typing.matchesHost = { _ in true }
      typing.predict("博物馆", at: typing.revision - 1)
      typing.predict("私人地点", at: typing.revision)
      typing.clear()
      typing.type("周一我想去", composing: false)
      typing.predict("博物馆", at: typing.revision)
      typing.clear(restricted: true)
      typing.type("我想去", composing: false)
      typing.predict("博物馆", at: typing.revision)
      #expect(defaults.data(forKey: PredictionMemory.key) == nil)
      #expect(typing.preferredPairCount == 0)
    }
  }

  @Test func glideShapesHandleImprecisionAndRepeatedLetters() {
    for language in [GlideLanguage.pinyin, .english] {
      let matcher = GlideMatcher(
        language: language, dictionary: Self.dictionary, index: Self.index, model: Self.context)
      let items =
        language == .english
        ? [("hello", "hello"), ("coffee", "coffee"), ("tomorrow", "tomorrow")]
        : [("nihao", "你好"), ("mingtian", "明天"), ("zaijian", "再见")]
      for width in [320.0, 396, 428] {
        let layout = GlideLayout(width: width)
        for (key, text) in items {
          let shape = layout.path(key)
          let noisy = shape.enumerated().map { i, p in
            CGPoint(x: p.x + (i.isMultiple(of: 2) ? 0.13 : -0.08), y: p.y + 0.1)
          }
          for path in [shape, noisy] {
            let choices = matcher.choices(for: path, width: width)
            #expect(choices.first?.text == text, "\(width) \(key) \(choices)")
            #expect(Set(choices.map(\.text)).count == choices.count)
          }
        }
      }
    }
  }

  @Test func privateTermsAndInvalidGlides() {
    let matcher = GlideMatcher(
      language: .pinyin, dictionary: Self.dictionary, index: Self.index, model: Self.context)
    let layout = GlideLayout(width: 396)
    let term = PersonalTerm(text: "星河书屋", spelling: "xingheshuwu", shortcut: "xhsw", kind: .place)
    #expect(
      matcher.choices(for: layout.path(term.spelling), width: 396, personal: [term]).first?.text
        == term.text)
    for path in [
      [], layout.path("aaa"), layout.path("qw"), Array(repeating: CGPoint.zero, count: 257),
      [CGPoint.zero, CGPoint(x: CGFloat.nan, y: 0)],
    ] {
      #expect(matcher.choices(for: path, width: 396).isEmpty)
    }
  }

  @Test func glidesOnlyCommitToTheCurrentSession() throws {
    try session { typing, defaults in
      var host = ""
      typing.insert = { host += $0 }
      let item = GlideChoice(text: "hello", spelling: "hello")
      let revision = typing.revision
      typing.clear()
      typing.commitGlide(item, from: .init(revision: revision, choices: [item]))
      typing.type("ni", composing: true)
      typing.commitGlide(item, from: .init(revision: typing.revision, choices: [item]))
      typing.clear(restricted: true)
      typing.commitGlide(item, from: .init(revision: typing.revision, choices: [item]))
      typing.clear(restricted: false)
      typing.paused = true
      typing.commitGlide(item, from: .init(revision: typing.revision, choices: [item]))
      typing.paused = false
      typing.glideEnabled = false
      #expect(!InputSession(defaults: defaults).canGlide)
      typing.commitGlide(item, from: .init(revision: typing.revision, choices: [item]))
      #expect(host.isEmpty)
      typing.glideEnabled = true
      typing.commitGlide(item, from: .init(revision: typing.revision, choices: []))
      #expect(host.isEmpty)
      for choice in [
        item, GlideChoice(text: "world", spelling: "world"),
        GlideChoice(text: "你好", spelling: "nihao"),
      ] {
        typing.commitGlide(choice, from: .init(revision: typing.revision, choices: [choice]))
      }
      #expect(host == "hello world 你好")
    }
  }

  @Test func phrasesUseTheSameReviewedReadingsOnBothLayouts() throws {
    let matcher = GlideMatcher(
      language: .pinyin, dictionary: Self.dictionary, index: Self.index, model: Self.context)
    let layout = GlideLayout(width: 396)
    let reviewed = String(decoding: Self.resource("Resources/Readings.tsv"), as: UTF8.self)
    #expect(reviewed.split(separator: "\n").count >= 40)
    for line in reviewed.split(separator: "\n") {
      let fields = line.split(separator: "\t")
      let key = fields[1].replacingOccurrences(of: " ", with: "")
      let word = String(fields[0])
      #expect(Self.dictionary.direct(key, limit: 128).contains(word), "\(key) \(word)")
      #expect(Self.index.words("p" + KeypadIndex.code(key)).contains(key))
    }
    try session { typing, _ in
      for (key, word) in [
        ("ditie", "地铁"), ("yinhang", "银行"), ("chuchai", "出差"), ("changsha", "长沙"), ("dizhi", "地址"),
        ("yinyue", "音乐"),
      ] {
        for input in [key, KeypadIndex.code(key)] {
          typing.clear()
          typing.type(input, composing: true)
          #expect(typing.choices.first?.text == word, "\(input) \(typing.choices.prefix(2))")
        }
        #expect(
          matcher.choices(for: layout.path(key), width: 396).contains(where: { $0.text == word }),
          "\(key)")
      }
    }
  }

  @Test func dictionaryUpgradePreservesUnchangedChoicesAndSkipsReorderedRows() throws {
    try session { _, defaults in
      let map = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/PreferenceMap.tsv")
      // Offsets for shi and dizhi in a99fcd5. The latter now starts with 地址.
      let data = Data(
        #"[{"row":326561,"column":1,"repeated":true},{"row":80511,"column":1,"repeated":true}]"#
          .utf8)
      defaults.set(data, forKey: "pinyinColumns-v10")
      let memory = CandidateMemory(defaults: defaults, migration: map)
      #expect(memory.count == 1)
      #expect(memory.preferred(for: "shi", in: Self.dictionary) == Self.dictionary.direct("shi")[1])
      #expect(memory.preferred(for: "dizhi", in: Self.dictionary) == nil)
      #expect(defaults.data(forKey: "pinyinColumns-v10") == nil)
      #expect(CandidateMemory(defaults: defaults).count == 1)
    }
  }
}
