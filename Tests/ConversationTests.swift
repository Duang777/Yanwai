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
    tsv: String(decoding: resource("Keyboard/Context.tsv"), as: UTF8.self),
    extended: ExtendedLexicon(data: resource("Keyboard/Extended.tsv")))
  private static let dictionary = Pinyin(
    tsv: String(decoding: resource("Resources/Pinyin.tsv"), as: UTF8.self))
  private static let shortcuts = Pinyin(
    tsv: String(decoding: resource("Keyboard/PinyinShortcuts.tsv"), as: UTF8.self))
  private static let index = KeypadIndex(data: resource("Keyboard/Keypad.tsv"))

  func session(_ run: (InputSession, UserDefaults) throws -> Void) throws {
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

  @Test func distinguishPlansFromCompletedActivities() throws {
    try session { typing, _ in
      for (key, text) in [
        ("niyaobuyaoyiqiquchizaofan", "你要不要一起去吃早饭"),
        ("jintianwanshangwomennengbunengyiqiquchiwanfan", "今天晚上我们能不能一起去吃晚饭"),
        ("chiwanfanyihouwomenyiqiqusanbuba", "吃完饭以后我们一起去散步吧"),
        ("dengwokaiwanhuizaigennilianxi", "等我开完会再跟你联系"),
        ("woxiangzaixuexiaofujinzhaogecanting", "我想在学校附近找个餐厅"),
      ] {
        for raw in [key, KeypadIndex.code(key)] {
          typing.clear()
          for letter in raw { typing.type(String(letter), composing: true) }
          #expect(
            typing.choices.first == Candidate(text: text, consumed: raw.count),
            "\(raw) \(typing.choices.first?.text ?? "")")
        }
      }
    }
  }

  @Test func cuesRespectDistanceAndNewDay() throws {
    let cues = try #require(Self.context.cues["吃晚饭"])
    func score(_ text: [String]) -> Int {
      var words = text
      return cues.score {
        guard let item = words.popLast() else { return nil }
        return .init(text: item, spelling: "", tag: Self.context.classes[item] ?? "")
      }
    }
    #expect(score(["晚上", "我们", "一起", "去"]) > score(["我们", "一起", "去"]))
    #expect(score(["晚上", "明天", "一起", "去"]) == score(["一起", "去"]))
    #expect(score(["晚上"] + Array(repeating: "我", count: 8)) == 0)
    #expect(Conversation(tsv: "@\t4\t99\t晚上\t吃晚饭").cues.isEmpty)
  }

  @Test func continueEditingAllowsSameCodeAndDoesNotCommit() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      let code = KeypadIndex.code("niyaobuyaoyiqiquchizaofan")
      typing.type(code, composing: true)
      let version = typing.revision
      var parts = try #require(typing.sentence?.parts)
      let index = try #require(parts.firstIndex { $0.text == "吃早饭" })
      parts[index].text = "外部内容"
      #expect(!typing.continueSentence(parts, at: version))
      parts[index].text = "吃晚饭"
      #expect(typing.continueSentence(parts, at: version))
      #expect(!typing.continueSentence(parts, at: version))
      #expect(typing.pinyin == code)
      typing.type("62", composing: true)
      #expect(typing.choices.first?.text == "你要不要一起去吃晚饭吗")
      #expect(typing.repairQuery() == nil && host.isEmpty)
      typing.space()
      #expect(host == "你要不要一起去吃晚饭吗")
    }
  }

  @Test func changeSpellingAndRebaseMultipleEdits() throws {
    try session { typing, _ in
      for numeric in [false, true] {
        typing.clear()
        let key = "mingtianshangwujiudianzaigongsikaihui"
        typing.type(numeric ? KeypadIndex.code(key) : key, composing: true)
        var parts = try #require(typing.sentence?.parts)
        let time = try #require(parts.firstIndex { $0.text == "九点" })
        let place = try #require(parts.firstIndex { $0.text == "公司" })
        parts[time].text = "十点半"
        parts[place].text = "会议室"
        #expect(typing.continueSentence(parts, at: typing.revision))
        let expected = "mingtianshangwushidianbanzaihuiyishikaihui"
        #expect(typing.pinyin == (numeric ? KeypadIndex.code(expected) : expected))
        #expect(typing.caret == typing.pinyin.count)
        typing.moveInComposition(by: -typing.caret)
        typing.type(numeric ? "96" : "wo", composing: true)
        #expect(typing.sentence?.text == "我明天上午十点半在会议室开会")
        typing.backspace()
        typing.backspace()
        #expect(typing.sentence?.text == "明天上午十点半在会议室开会")
        #expect(typing.recent.isEmpty)
      }
    }
  }

  @Test func mealAlternativesObeyLiteralKeysAndStaleResults() throws {
    try session { typing, _ in
      let prefix = KeypadIndex.code("niyaobuyaoyiqiqu")
      typing.type(prefix + "chizao" + KeypadIndex.code("fan"), composing: true)
      #expect(!typing.wordSwitches.contains { $0.choices.contains { $0.text == "吃晚饭" } })
      let parts = try #require(typing.sentence?.parts)
      let version = typing.revision
      typing.clear(restricted: true)
      #expect(!typing.continueSentence(parts, at: version))
      #expect(typing.pinyin.isEmpty)
    }
  }

  @Test func manualTimeChoiceReranksLaterWordsWithoutOverridingExplicitMeal() throws {
    try session { typing, _ in
      typing.type(KeypadIndex.code("mingtianwanshangqidianyiqiquchiwanfanma"), composing: true)
      @MainActor func choose(_ text: String) throws {
        let item = try #require(
          typing.wordSwitches.first { $0.choices.contains { $0.text == text } })
        let word = try #require(item.choices.first { $0.text == text })
        typing.switchWord(item, to: word, at: typing.revision)
      }
      if typing.sentence?.text.contains("早上") == true { try choose("晚上") }
      #expect(typing.sentence?.text.contains("吃晚饭") == true)
      try choose("早上")
      #expect(typing.sentence?.text.contains("吃早饭") == true)
      try choose("吃完饭")
      try choose("晚上")
      #expect(typing.sentence?.text.contains("吃完饭") == true)
    }
  }

  @Test func selectingAnEarlierPrefixKeepsTheRestOfTheDraft() throws {
    try session { typing, _ in
      let code = KeypadIndex.code("niyaobuyaoyiqiquchizaofan")
      typing.type(code, composing: true)
      let meal = try #require(typing.wordSwitches.first)
      let dinner = try #require(meal.choices.first { $0.text == "吃晚饭" })
      typing.switchWord(meal, to: dinner, at: typing.revision)
      let first = try #require(typing.choices.first { $0.text == "你" })
      typing.select(first)
      #expect(typing.recent == "你")
      #expect(typing.choices.first?.text == "要不要一起去吃晚饭")
    }
  }

  @Test func compactSwitcherReachesEverySameCodeMeal() throws {
    try session { typing, _ in
      typing.type(KeypadIndex.code("mingtianwanshangqidianyiqiquchiwanfanma"), composing: true)
      var meals = Set<String>()
      for _ in 0..<3 {
        let item = try #require(typing.wordSwitches.first { $0.part.text.hasPrefix("吃") })
        meals.insert(item.part.text)
        let next = try #require(item.next)
        typing.switchWord(item, to: next, at: typing.revision)
      }
      #expect(meals == ["吃晚饭", "吃早饭", "吃完饭"])
    }
  }

  @Test func oversizeDraftEditIsAtomic() throws {
    try session { typing, _ in
      let key = "mingtianshangwujiudian" + String(repeating: "nihao", count: 27) + "wo"
      typing.type(key, composing: true)
      let original = typing.choices
      var parts = try #require(typing.sentence?.parts)
      let clock = try #require(parts.firstIndex { $0.text == "九点" })
      parts[clock].text = "十一点半"
      let version = typing.revision
      #expect(!typing.continueSentence(parts, at: version))
      #expect(typing.pinyin == key && typing.revision == version && typing.choices == original)
    }
  }

  @Test func longPreviewKeepsCompleteWords() {
    let path = SentencePath(parts: [
      .init(id: 0, spelling: "mingtian", text: "明天"),
      .init(id: 8, spelling: "zaoshang", text: "早上"),
      .init(id: 16, spelling: "ditiezhan", text: "地铁站"),
      .init(id: 25, spelling: "jian", text: "见"),
    ])
    #expect(path.twoLines == "明天早上\n地铁站见")
  }

  @Test func contextChangesTheEndingEvenWithTheSameFinalWord() {
    var covered = Set<Conversation.Situation>()
    for (clause, target) in [
      ("我还在路上", "可能会晚到十分钟"), ("我在路上了，可能会晚到", "十分钟"),
      ("如果明天下雨", "我们就不去爬山了"), ("如果明天天气好", "我们就一起去公园散步"),
      ("我们后天下午", "在公司见面"), ("你后天下午", "有空吗"),
      ("我们明天晚上", "一起吃饭吧"), ("你明天几点", "可以出发"),
      ("我在酒店门口", "等你"), ("我们在酒店门口", "见面"),
      ("我正在上课", "晚点联系你"), ("请把地址", "发给我"),
      ("我们下班后", "一起吃饭吧"), ("能帮我", "看一下吗"),
      ("你现在方便", "接电话吗"), ("我们周末", "一起去公园"), ("我开完会", "再给你回电话"),
    ] {
      if let situation = Self.context.situation(in: clause) { covered.insert(situation) }
      let results = Self.context.next(clause, personal: [])
      #expect(results.first == target, "\(clause) \(results)")
      #expect(results.count <= 6 && results.count == Set(results).count)
    }
    #expect(covered == Set(Conversation.Situation.allCases))
    #expect(Self.context.next("你明天，下午", personal: []).first == "三点")
    #expect(Self.context.next("我们下午。你下午", personal: []).first == "有空吗")
    #expect(Self.context.next("我们明天下午", personal: ["我们明天下午去理发"]).first == "去理发")
  }

  @Test func contextualChoicesUseSeparateStableLearningRows() throws {
    try session { typing, defaults in
      typing.rememberPairs = true
      typing.matchesHost = { _ in true }
      for _ in 0..<2 {
        typing.clear()
        typing.type("我们明天下午", composing: false)
        typing.predict("几点见面", at: typing.revision)
      }
      let restored = InputSession(defaults: defaults, conversation: Self.context)
      restored.type("我们后天下午", composing: false)
      #expect(restored.predictions.first == "几点见面")
      #expect(restored.predictionDraft()?.options.first?.text == "几点见面")
      restored.clear()
      restored.type("你后天下午", composing: false)
      #expect(restored.predictions.first == "有空吗")
      let stored = try #require(defaults.data(forKey: PredictionMemory.key))
      #expect(!String(decoding: stored, as: UTF8.self).contains("见面"))
      restored.resetPairs()
      #expect(restored.preferredPairCount == 0)
    }
  }

  @Test func keyedPredictionAcceptsInitialsAndPartialPinyinOnlyOnExplicitTap() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      for key in ["zg", "zgs", "zaigs", "zgsjian", "zaigongsi"] {
        typing.clear()
        host = ""
        typing.type("我们明天下午", composing: false)
        typing.type(KeypadIndex.code(key), composing: true)
        let suggestion = try #require(typing.keyedPrediction, "\(key)")
        #expect(suggestion == "在公司见面")
        #expect(host == "我们明天下午")
        let version = typing.revision
        typing.acceptKeyedPrediction("别的内容", at: version)
        typing.acceptKeyedPrediction(suggestion, at: version - 1)
        #expect(!typing.pinyin.isEmpty && host == "我们明天下午")
        typing.acceptKeyedPrediction(suggestion, at: version)
        typing.acceptKeyedPrediction(suggestion, at: version)
        #expect(host == "我们明天下午在公司见面" && typing.pinyin.isEmpty)
      }
    }
  }

  @Test func continuationCannotTakeOverNormalTypingOrWriteToAnotherHost() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.type("我们明天下午", composing: false)
      typing.type("947", composing: true)
      let suggestion = try #require(typing.keyedPrediction)
      let top = try #require(typing.choices.first)
      #expect(top.text == "ZIP")
      host = "其他输入框"
      typing.acceptKeyedPrediction(suggestion, at: typing.revision)
      #expect(host == "其他输入框" && typing.pinyin == "947")
      typing.filterEnglish()
      #expect(typing.keyedPrediction == nil)
      typing.filterEnglish()
      typing.moveInComposition(by: -1)
      #expect(typing.keyedPrediction == nil)
      typing.moveInComposition(by: 1)
      typing.chooseReading(try #require(typing.readings.first))
      #expect(typing.keyedPrediction == nil)
      typing.clear()
      typing.type("我们明天下午", composing: false)
      typing.type("947", composing: true)
      typing.space()
      #expect(host.hasSuffix("ZIP"))
    }
  }

  @Test func keyedPredictionRespectsPrivacyAndInputBoundaries() throws {
    try session { typing, _ in
      for value in [
        "验证码我们明天下午", "密码我们明天下午", "123我们明天下午",
        "我们明天下午。", "https://我们明天下午", String(repeating: "哈", count: 80) + "我们明天下午",
      ] {
        typing.clear()
        typing.type(value, composing: false)
        typing.type("947", composing: true)
        #expect(typing.keyedPrediction == nil)
      }
      typing.clear()
      typing.type("我们明天下午", composing: false)
      typing.type("9", composing: true)
      #expect(typing.keyedPrediction == nil)
      typing.type("47", composing: true)
      typing.predictionsEnabled = false
      #expect(typing.keyedPrediction == nil)
      typing.predictionsEnabled = true
      typing.abbreviations = false
      #expect(typing.keyedPrediction == nil)
      typing.abbreviations = true
      typing.type("5", composing: true)
      typing.toggleCompact()
      #expect(typing.keyedPrediction == nil)
      typing.clear(restricted: true)
      typing.type("我们明天下午", composing: false)
      typing.type("947", composing: true)
      #expect(typing.keyedPrediction == nil)
    }
  }

  @Test func letterSentencesSurfaceWithoutModeChanges() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      for (input, text) in [
        ("wmmtxwzgsjm", "我们明天下午在公司见面"),
        ("womenmtzgskaihui", "我们明天在公司开会"),
        ("wommingtzgskh", "我们明天在公司开会"),
        ("wmmtxiawzgongsijianm", "我们明天下午在公司见面"),
        ("wozaiditiezmenkdn", "我在地铁站门口等你"),
      ] {
        typing.clear()
        host = ""
        for key in input { typing.type(String(key), composing: true) }
        #expect(!typing.compactMode && typing.pinyin == input)
        #expect(typing.choices.first == Candidate(text: text, consumed: input.count))
        #expect(Set(typing.choices.map(\.text)).count == typing.choices.count)
        #expect(host.isEmpty)
        typing.space()
        #expect(host == text && typing.pinyin.isEmpty && typing.compactPaths.isEmpty)
      }
    }
  }

  @Test func letterBlendsDoNotChangeDigitVocabulary() {
    let model = Self.context.compactModel()
    for spelling in ["mingt", "mtian", "ditiez", "dtzhan"] {
      let word = spelling.hasPrefix("m") ? "明天" : "地铁站"
      #expect(model.readings[spelling]?.contains { $0.text == word } == true)
      #expect(
        model.digits[KeypadIndex.code(spelling)]?.contains {
          $0.text == word && $0.spelling == spelling
        } != true)
    }
    for (text, syllables) in Self.context.syllables {
      #expect(
        syllables.replacingOccurrences(of: ".", with: "") == Self.context.primaryReading[text])
      #expect(Self.context.letterBlends(for: text).count <= 14)
    }
  }

  @Test func letterAmbiguitiesRemainLockedUntilUndone() throws {
    try session { typing, _ in
      typing.type("nmtjdyk", composing: true)
      let change = try #require(typing.compactShortcuts.first { $0.text == "九点" })
      let stale = typing.revision
      typing.replaceCompact(change, at: stale)
      typing.type("ma", composing: true)
      #expect(typing.choices.first?.text == "你明天九点有空吗")
      typing.undoCompactChange(at: stale)
      #expect(typing.canUndoCompactChange)
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first?.text == "你明天几点有空吗")
      #expect(typing.pinyin == "nmtjdykma" && typing.recent.isEmpty)
      typing.clear()
      typing.type("nmtjdkycf", composing: true)
      #expect(typing.compactShortcuts.contains { $0.text == "吃饭" })
      typing.clear()
      typing.type("qnfgyjgt", composing: true)
      #expect(!typing.compactChanges.contains { $0.text == "文件" })
      #expect(typing.compactShortcuts.contains { $0.text == "她" })
    }
  }

  @Test func editAndRestorePreserveAutomaticLetterInput() throws {
    try session { typing, _ in
      let raw = "wommingtzgskh"
      typing.type(raw, composing: true)
      let choice = try #require(typing.choices.first)
      typing.moveInComposition(by: -3)
      typing.expandCompact(choice, at: typing.revision)
      #expect(typing.sentence?.text == choice.text)
      #expect(typing.pinyin == "womenmingtianzaigongsikaihui")
      typing.restoreCompact()
      #expect(!typing.compactMode && typing.caret == raw.count - 3 && typing.pinyin == raw)
      typing.toggleCompact()
      typing.toggleCompact()
      #expect(typing.compactPaths.isEmpty)
      typing.cancelComposition()
      typing.type(raw, composing: true)
      #expect(!typing.compactPaths.isEmpty)
    }
  }

  @Test func letterContinuationsRespectTypedLettersAndHost() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      for spelling in ["zgs", "zaigs", "zaigongs", "zgongsij", "zaigongsijian"] {
        typing.clear()
        host = ""
        typing.type("我们明天下午", composing: false)
        typing.type(spelling, composing: true)
        let phrase = try #require(typing.keyedPrediction, "\(spelling)")
        #expect(phrase == "在公司见面")
        let revision = typing.revision
        typing.acceptKeyedPrediction(phrase, at: revision - 1)
        #expect(host == "我们明天下午")
        typing.acceptKeyedPrediction(phrase, at: revision)
        typing.acceptKeyedPrediction(phrase, at: revision)
        #expect(host == "我们明天下午在公司见面")
      }
      for raw in ["wgs", "ZGS", "94s", "zgsjmextra"] {
        typing.clear()
        typing.type("我们明天下午", composing: false)
        typing.type(raw, composing: true)
        #expect(typing.keyedPrediction == nil)
      }
      typing.clear()
      typing.type("我们明天下午", composing: false)
      typing.type("zgs", composing: true)
      host = "别的输入框"
      typing.acceptKeyedPrediction("在公司见面", at: typing.revision)
      #expect(host == "别的输入框" && typing.pinyin == "zgs")
      typing.space()
      #expect(!host.contains("见面"))
    }
  }

  @Test func letterAutoModeDoesNotOverridePersonalTermsOrPrivacyControls() throws {
    try session { typing, _ in
      var terms = PersonalDictionary()
      try terms.save(
        PersonalTerm(text: "星河书屋", spelling: "xingheshuwu", shortcut: "wmmtxwzgsjm", kind: .place))
      typing.reloadTerms(terms)
      typing.type("wmmtxwzgsjm", composing: true)
      #expect(typing.choices.first?.text == "星河书屋" && typing.compactPaths.isEmpty)
      typing.reloadTerms(PersonalDictionary())
      #expect(typing.choices.first?.text == "我们明天下午在公司见面")
      typing.paused = true
      #expect(typing.compactPaths.isEmpty)
      typing.paused = false
      typing.abbreviations = false
      #expect(typing.compactPaths.isEmpty)
      typing.abbreviations = true
      typing.clear(restricted: true)
      typing.type("wmmtxwzgsjm", composing: true)
      #expect(typing.compactPaths.isEmpty)
    }
  }

  @Test func ordinaryPinyinAndEnglishHavePriorityOverLetterBlends() throws {
    try session { typing, _ in
      for (key, target) in [
        ("womenmingtian", "我们明天"), ("nihaoshijie", "你好世界"), ("nizaiganshenme", "你在干什么"),
        ("nixianzaizaiganshenme", "你现在在干什么"), ("happybirthday", "happy birthday"),
        ("thankyou", "thank you"), ("seeyoutomorrow", "see you tomorrow"),
        ("meeting", "meeting"), ("woyongiphone", "我用 iPhone"), ("qingfagepdf", "请发个 PDF"),
        ("GitHub", "GitHub"),
      ] {
        typing.clear()
        typing.type(key, composing: true)
        #expect(
          typing.choices.first?.text == target && typing.compactPaths.isEmpty,
          "\(key) \(typing.choices.first?.text ?? "-")")
      }
      typing.clear()
      typing.type("qingnibawenjianfageita", composing: true)
      let item = try #require(typing.wordSwitches.first)
      let other = try #require(item.choices.first { $0.text == "发给她" })
      typing.switchWord(item, to: other, at: typing.revision)
      #expect(typing.choices.first?.text == "请你把文件发给她")
      typing.clear()
      typing.type("wozaidengta", composing: true)
      let standalone = try #require(typing.wordSwitches.first)
      let it = try #require(standalone.choices.first { $0.text == "它" })
      typing.switchWord(standalone, to: it, at: typing.revision)
      #expect(typing.choices.first?.text == "我在等它")
    }
  }

  @Test func anAutomaticReadingDoesNotSuppressLongSentenceRepairs() throws {
    try session { typing, _ in
      let raw = "wojintianxiabnhuiwanyidian"
      typing.type(raw, composing: true)
      #expect(!typing.compactPaths.isEmpty)
      let query = try #require(typing.repairQuery())
      let suggestion = try #require(
        TypoRepair(model: Self.context).suggestions(query).first {
          $0.text == "我今天下班会晚一点"
        })
      typing.applyRepair(suggestion)
      #expect(typing.compactPaths.isEmpty && typing.choices.first?.text == suggestion.text)
      typing.undoRepair()
      #expect(typing.pinyin == raw && typing.recent.isEmpty)
    }
  }

  @Test func bothLayoutsLearnOnlyTheCommittedSentence() async throws {
    var requests = [LearningRequest]()
    for numeric in [false, true] {
      for segments in [["wokaiwanhuizaigeinihuidianhua"], ["wokaiwanhui", "zaigeinihuidianhua"]] {
        try session { typing, _ in
          typing.nineKeys = numeric
          var host = ""
          typing.insert = { host += $0 }
          typing.matchesHost = { host.hasSuffix($0) }
          for raw in segments {
            for key in numeric ? KeypadIndex.code(raw) : raw {
              typing.type(String(key), composing: true)
              #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
            }
            let first = try #require(typing.choices.first)
            #expect(first.consumed == raw.count)
            typing.select(first)
          }
          #expect(host == "我开完会再给你回电话")
          let ticket = typing.revision
          requests.append(try #require(typing.localRequest(at: ticket, from: .zh, to: .en)))
          typing.type(numeric ? "6" : "n", composing: true)
          #expect(typing.localRequest(at: ticket, from: .zh, to: .en) == nil)
          #expect(host == "我开完会再给你回电话")
        }
      }
    }
    let local = LearningEngine(url: nil)
    for input in requests {
      let item = try #require(await local.local(input, deferVocabulary: true).first)
      #expect(item.text(.en) == "I’ll call you back after the meeting.")
      #expect(item.segments(.en).1 == "call you back")
    }
  }

  @Test func freshClauseCannotReuseTheLastLessonOrBypassPrivacy() throws {
    try session { typing, _ in
      let sentence = "我开完会再给你回电话"
      typing.type(sentence, composing: false)
      let old = typing.revision
      typing.type("。她下课后再联系我！", composing: false)
      #expect(typing.localRequest(at: old, from: .zh, to: .en) == nil)
      let newer = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(newer.text == "她下课后再联系我！")
      #expect(FollowUp.match(newer)?.sentence == "She’ll get in touch with me after class.")
      typing.clear()
      typing.type("我快到了", composing: false)
      #expect(typing.suggestions(from: .zh).first?.text(.en) == "I’m almost there.")
      for prefix in [
        "验证码。", "我的密码。", "123。", "@。", "https://host。", String(repeating: "甲", count: 80) + "。",
      ] {
        typing.clear()
        typing.type(prefix + sentence, composing: false)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
      typing.clear()
      typing.type(sentence, composing: false)
      typing.paused = true
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.paused = false
      typing.clear(restricted: true)
      typing.type(sentence, composing: false)
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
  }
  @Test func followUpInitialsAndOfflineLearningOnBothLayouts() async throws {
    var requests = [LearningRequest]()
    for (key, expected) in [
      ("wkwhzgnhdh", "我开完会再给你回电话"), ("wxbzgnhxx", "我下班再给你回消息"),
      ("wbhgnhdh", "我不会给你回电话"), ("wdjzgnfxx", "我到家再给你发消息"),
    ] {
      try session { typing, _ in
        for numeric in [false, true] {
          typing.clear()
          var host = ""
          typing.insert = { host += $0 }
          let input = numeric ? KeypadIndex.code(key) : key
          for letter in input {
            typing.type(String(letter), composing: true)
            if numeric && typing.pinyin.count == 4 { typing.toggleCompact() }
          }
          #expect(typing.choices.first == Candidate(text: expected, consumed: input.count))
          #expect(
            host.isEmpty && typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
          typing.space()
          #expect(host == expected)
          requests.append(
            try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
        }
      }
    }
    for request in requests { #expect(FollowUp.match(request) != nil) }
  }

  @Test func alternativeEndingsAreExplicitCurrentAndHostBound() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      for key in ["zgn", KeypadIndex.code("zgn")] {
        for phrase in ["再给你回电话", "再给你回消息", "再给你发邮件"] {
          typing.clear()
          host = ""
          typing.type("我开完会", composing: false)
          typing.type(key, composing: true)
          let version = typing.revision
          #expect(typing.keyedPredictions.contains(phrase), "\(typing.keyedPredictions)")
          #expect(typing.keyedPrediction == typing.keyedPredictions.first)
          typing.acceptKeyedPrediction(phrase, at: version - 1)
          typing.acceptKeyedPrediction("再给她回电话", at: version)
          #expect(host == "我开完会" && typing.pinyin == key)
          typing.acceptKeyedPrediction(phrase, at: version)
          typing.acceptKeyedPrediction(phrase, at: version)
          #expect(host == "我开完会" + phrase && typing.pinyin.isEmpty)
        }
      }
      typing.clear()
      typing.type("我开完会", composing: false)
      typing.type("zgn", composing: true)
      host = "别的输入框"
      typing.acceptKeyedPrediction("再给你发邮件", at: typing.revision)
      #expect(host == "别的输入框" && typing.pinyin == "zgn")
      typing.type("f", composing: true)
      #expect(typing.keyedPredictions == ["再给你发邮件"])
      typing.clear()
      typing.type("验证码。我开完会", composing: false)
      typing.type("zgn", composing: true)
      #expect(typing.keyedPredictions.isEmpty)
    }
  }

  @Test func repeatedContinuationCanBeForgottenWithoutChangingOrdinarySelection() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.rememberPairs = true
      for _ in 0..<2 {
        typing.clear()
        typing.type("我开完会", composing: false)
        typing.type("zgn", composing: true)
        typing.acceptKeyedPrediction("再给你回消息", at: typing.revision)
      }
      typing.clear()
      typing.type("我下班后", composing: false)
      typing.type(KeypadIndex.code("zgn"), composing: true)
      let choices = typing.choices
      #expect(typing.keyedPrediction == "再给你回消息")
      typing.resetPairs()
      #expect(typing.keyedPrediction == "再给你回电话" && typing.choices == choices)
      typing.moveInComposition(by: -1)
      #expect(typing.keyedPredictions.isEmpty)
      typing.moveInComposition(by: 1)
      typing.predictionsEnabled = false
      #expect(typing.keyedPredictions.isEmpty)
    }
  }

  @Test func reviseContinuationChangesOnlyTheEndingAndItsLearning() throws {
    try session { typing, defaults in
      let prefix = "原文🙂"
      var host = prefix
      var removed = ""
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.insert = { host += $0 }
      typing.delete = { removed.insert(host.removeLast(), at: removed.startIndex) }
      typing.learnNineKeys = true
      typing.rememberPairs = true
      for raw in ["zgn", KeypadIndex.code("zgn")] {
        host = prefix
        removed = ""
        typing.clear()
        typing.type("我开完会", composing: false)
        typing.type(raw, composing: true)
        typing.acceptKeyedPrediction("再给你回电话", at: typing.revision)
        let receipt = try #require(typing.review)
        #expect(receipt.isContinuation && receipt.raw == raw)
        #expect(receipt.previous == "我开完会")
        let replacement = try #require(receipt.alternatives.first { $0.text == "再给你回消息" })
        #expect(
          typing.revise(Candidate(text: "再联系你", consumed: raw.count), at: receipt.revision)
            == .stale)
        #expect(typing.revise(replacement, at: receipt.revision) == .applied)
        #expect(typing.revise(replacement, at: receipt.revision) == .stale)
        #expect(removed == "电话" && host == prefix + "我开完会再给你回消息")
        let updated = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
        #expect(FollowUp.match(updated)?.focus == "text you back")
        #expect(typing.habitCount == 0)
      }
      let persisted = PredictionMemory(defaults: defaults)
      #expect(persisted.picks.count == 1 && persisted.picks.first?.count == 2)
      #expect(Self.context.next("我下班", personal: [], memory: persisted).first == "再给你回消息")
    }
  }

  @Test func retractTappedAndTypedContinuationsRestoresOnlyTheirOwnInput() throws {
    try session { typing, defaults in
      var host = ""
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.rememberPairs = true
      for raw in ["", "zgn", KeypadIndex.code("zgn")] {
        host = ""
        typing.clear()
        typing.type("我开完会", composing: false)
        if raw.isEmpty {
          typing.predict("再给你发邮件", at: typing.revision)
        } else {
          typing.type(raw, composing: true)
          typing.acceptKeyedPrediction("再给你发邮件", at: typing.revision)
        }
        let review = try #require(typing.review)
        #expect(typing.preferredPairCount == 1)
        #expect(typing.revise(nil, at: review.revision) == .applied)
        #expect(host == "我开完会" && typing.recent == host)
        #expect(typing.pinyin == raw && typing.caret == raw.count)
        #expect(
          typing.preferredPairCount == 0 && defaults.data(forKey: PredictionMemory.key) == nil)
        let candidates = raw.isEmpty ? typing.predictions : typing.keyedPredictions
        #expect(candidates.contains("再给你发邮件"))
      }
    }
  }

  @Test func continuationReviewNeverCrossesFieldsOrAcceptsPrivateCompletions() throws {
    try session { typing, _ in
      var host = ""
      var same = true
      typing.insert = { host += $0 }
      typing.delete = { Issue.record("Unexpected deletion") }
      typing.endContextLength = { same ? host.utf16.count : nil }
      typing.matchesHost = { same && host.hasSuffix($0) }
      typing.type("我开完会", composing: false)
      typing.predict("再给你回电话", at: typing.revision)
      let version = try #require(typing.review?.revision)
      same = false
      #expect(typing.revise(nil, at: version) == .stale)
      same = true
      typing.clear()
      typing.type("我开完会后去星河书屋", composing: false)
      typing.pin(typing.recent, at: typing.revision)
      typing.personalSuggestions = true
      typing.clear()
      typing.type("我开完会", composing: false)
      typing.predict("后去星河书屋", at: typing.revision)
      #expect(typing.recent == "我开完会后去星河书屋" && typing.review == nil)
      typing.clear()
      typing.type("我开完会", composing: false)
      typing.predict("再给你回消息", at: typing.revision)
      let second = try #require(typing.review)
      #expect(!second.alternatives.contains { $0.text.contains("星河书屋") })
      typing.paused = true
      #expect(typing.revise(nil, at: second.revision) == .stale)
    }
  }

  @Test func clockQuestionsRespectTheFinalParticleAndExplicitSelection() throws {
    try session { typing, _ in
      for digits in [false, true] {
        typing.clear()
        let raw = "nmtshangwujdkh"
        let input = digits ? KeypadIndex.code(raw) : raw
        for letter in input {
          typing.type(String(letter), composing: true)
          if typing.pinyin.count == 4 { typing.toggleCompact() }
        }
        #expect(typing.choices.first?.text == "你明天上午几点开会")
        let choice = try #require(typing.compactChanges.first { $0.text == "九点" })
        typing.replaceCompact(choice, at: typing.revision)
        #expect(typing.choices.first?.text == "你明天上午九点开会")
        typing.undoCompactChange(at: typing.revision)
        #expect(typing.choices.first?.text == "你明天上午几点开会")
        typing.type(digits ? "62" : "ma", composing: true)
        #expect(typing.choices.first?.text == "你明天上午九点开会吗")
        typing.space()
        let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
        #expect(typing.translationInput(at: typing.revision) == nil)
        #expect(Schedule.match(request)?.sentence == "Is your meeting at nine tomorrow morning?")
      }
      for (key, result) in [
        ("nixwjddgs", "你下午几点到公司"), ("nixzfangbianma", "你现在方便吗"),
        ("womenxwsdbjm", "我们下午三点半见面"),
        ("nmtzaoshangjdqichuang", "你明天早上几点起床"), ("nmtwanshangjdhj", "你明天晚上几点回家"),
        ("wmmtswjdjm", "我们明天上午九点见面"), ("nimingtianjiudiankaihuima", "你明天九点开会吗"),
      ] {
        typing.clear()
        typing.type(KeypadIndex.code(key), composing: true)
        typing.toggleCompact()
        #expect(typing.choices.first?.text == result)
      }
    }
  }

  @Test func aLetterConstraintBeatsTheUsualTimeOfDay() throws {
    try session { typing, _ in
      for (lead, letter, tail, expected) in [
        ("nmt", "z", "aoshangjdhj", "你明天早上几点回家"),
        ("nmt", "w", "anshangjdqichuang", "你明天晚上几点起床"),
      ] {
        typing.clear()
        let input = KeypadIndex.code(lead) + letter + KeypadIndex.code(tail)
        typing.type(input, composing: true)
        typing.toggleCompact()
        #expect(typing.choices.first?.text == expected)
        #expect(
          typing.compactPaths.allSatisfy {
            NineKey.matches($0.parts.map(\.spelling).joined(), mask: input)
          })
      }
      typing.clear()
      typing.type("nmtshangwujiudiankh", composing: true)
      typing.toggleCompact()
      #expect(typing.choices.first?.text == "你明天上午九点开会")
    }
  }

  @Test func learnedClockRespectsTheQuestionAndCanBeForgotten() throws {
    try session { typing, _ in
      typing.learnNineKeys = true
      @MainActor func begin(_ key: String) {
        typing.clear()
        typing.type(KeypadIndex.code(key), composing: true)
        typing.toggleCompact()
      }
      for _ in 0..<2 {
        begin("nmtshangwujdkh")
        #expect(typing.choices.first?.text == "你明天上午几点开会")
        let clock = try #require(typing.compactChanges.first { $0.text == "九点" })
        typing.replaceCompact(clock, at: typing.revision)
        typing.select(try #require(typing.choices.first))
      }
      begin("nmtshangwujdyk")
      #expect(typing.choices.first?.text == "你明天上午几点有空")
      #expect(typing.preferredNineKey == nil)
      begin("nmtshangwujdkh")
      #expect(typing.preferredNineKey?.text == "你明天上午九点开会")
      #expect(typing.repairQuery() == nil)
      typing.forgetCurrentCode(at: typing.revision)
      #expect(typing.choices.first?.text == "你明天上午几点开会")
    }
  }

  @Test func meetingTimeLessonsRespectUncertaintyAndDirection() async throws {
    let engine = LearningEngine(url: nil)
    for (zh, en, focus) in [
      ("你明天上午几点开会", "What time is your meeting tomorrow morning?", "What time"),
      ("你下午几点到公司", "What time will you get to the office this afternoon?", "What time"),
      ("您明天几点去公司", "What time are you heading to the office tomorrow?", "What time"),
      ("你们明天几点开会", "What time is your meeting tomorrow?", "What time"),
      ("你明天几点可以出发？", "What time can you leave tomorrow?", "What time"),
      ("你明天上午九点开会吗？", "Is your meeting at nine tomorrow morning?", "at nine"),
      (
        "我们明天下午三点半在公司见面", "We’re meeting at the office at three thirty tomorrow afternoon.",
        "at three thirty"
      ),
    ] {
      let item = try #require(await engine.local(.init(zh, from: .zh, to: .en)).first)
      #expect(item.text(.en) == en && item.segments(.en).1 == focus)
    }
    for bad in ["你明天上午九点不开会吗", "你明天上午九点开会吗还是下午", "你明天上午9点开会吗", "我们今天下午九点见面", "你明天上午九点开会"] {
      #expect(Schedule.match(.init(bad, from: .zh, to: .en)) == nil)
    }
    #expect(Schedule.match(.init("你明天上午九点开会吗", from: .zh, to: .ko)) == nil)
  }

  @Test func pairedAppointmentsKeepTheirSelectedTimeInBothLayouts() async throws {
    let rows = String(decoding: Self.resource("Tools/CompactAppointmentPairs.tsv"), as: UTF8.self)
      .split(separator: "\n")
    let expected = [
      ("What time will you be back tonight?", "tonight"),
      ("What time will you be back this morning?", "this morning"),
      (
        "What time will you be home in the evening the day after tomorrow?",
        "in the evening the day after tomorrow"
      ),
      (
        "What time will you be home in the morning the day after tomorrow?",
        "in the morning the day after tomorrow"
      ),
      ("You’re meeting at two this afternoon.", "at two"),
      ("What time are you meeting this afternoon?", "What time"),
      ("You’re meeting at two tomorrow afternoon.", "at two"),
      ("What time are you meeting tomorrow afternoon?", "What time"),
      ("Are you meeting at two in the afternoon the day after tomorrow?", "at two"),
      ("What time are you meeting in the afternoon the day after tomorrow?", "What time"),
      ("What time is your meeting this morning?", "What time"),
      ("Is your meeting at nine this morning?", "at nine"),
      ("What time do you start work tomorrow morning?", "What time"),
      ("What time do you start work tomorrow evening?", "What time"),
      ("What time are you getting up in the evening the day after tomorrow?", "What time"),
      ("What time are you getting up in the morning the day after tomorrow?", "What time"),
    ]
    try #require(rows.count == expected.count)
    let engine = LearningEngine(url: nil)
    for numeric in [true, false] {
      var requests = [LearningRequest]()
      try session { typing, _ in
        var host = ""
        typing.insert = { host += $0 }
        typing.learnNineKeys = false
        for row in rows {
          let fields = row.split(separator: "\t")
          let spelling = String(fields[0])
          let target = String(fields[1])
          let input = numeric ? KeypadIndex.code(spelling) : spelling
          typing.clear()
          host = ""
          for key in input {
            typing.type(String(key), composing: true)
            if typing.pinyin.count == 4 { typing.toggleCompact() }
          }
          let original = try #require(typing.choices.first)
          if original.text != target {
            try #require(numeric)
            let option = try #require(
              typing.compactShortcuts.first { $0.target == target },
              "\(row) \(typing.compactShortcuts)")
            typing.replaceCompact(option, at: typing.revision)
            #expect(typing.choices.first?.text == target)
            typing.undoCompactChange(at: typing.revision)
            #expect(typing.choices.first == original)
            typing.replaceCompact(option, at: typing.revision)
          }
          #expect(host.isEmpty && typing.pinyin == input)
          #expect(typing.repairQuery() == nil)
          typing.space()
          #expect(host == target && typing.recent == target)
          requests.append(
            try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en)))
        }
      }
      for (request, answer) in zip(requests, expected) {
        let lesson = try #require(await engine.local(request).first, "\(request.text)")
        #expect(lesson.personal?.original == request.text)
        #expect(lesson.text(.en) == answer.0 && lesson.segments(.en).1 == answer.1)
        #expect(lesson.personal?.isVerifiedPattern == true)
      }
    }
  }

  @Test func appointmentReselectionInvalidatesThePriorLesson() async throws {
    var requests = [LearningRequest]()
    try session { typing, _ in
      var host = "🌙 "
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      for (key, original, alternate) in [
        ("nmtwsjdhuilai", "你明天晚上几点回来", "你明天早上几点回来"),
        ("nmtxwldjm", "你明天下午两点见面", "你明天下午几点见面"),
      ] {
        typing.clear()
        host = "🌙 "
        typing.type(KeypadIndex.code(key), composing: true)
        typing.toggleCompact()
        #expect(!typing.compactShortcuts.contains { $0.text == "下雨" })
        typing.select(try #require(typing.choices.first))
        #expect(host == "🌙 " + original)
        let receipt = try #require(typing.review)
        requests.append(try #require(typing.localRequest(at: receipt.revision, from: .zh, to: .en)))
        let choice = try #require(receipt.alternatives.first { $0.text == alternate })
        #expect(
          receipt.englishFocus(for: choice)
            == (alternate.contains("早上") ? "tomorrow morning" : "What time"))
        #expect(typing.revise(choice, at: receipt.revision) == .applied)
        #expect(typing.localRequest(at: receipt.revision, from: .zh, to: .en) == nil)
        #expect(typing.revise(choice, at: receipt.revision) == .stale)
        #expect(host == "🌙 " + alternate)
        let updated = typing.revision
        requests.append(try #require(typing.localRequest(at: updated, from: .zh, to: .en)))
        typing.type("64", composing: true)
        #expect(typing.localRequest(at: updated, from: .zh, to: .en) == nil)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
    }
    let answers = [
      ("What time will you be back tomorrow evening?", "tomorrow evening"),
      ("What time will you be back tomorrow morning?", "tomorrow morning"),
      ("You’re meeting at two tomorrow afternoon.", "at two"),
      ("What time are you meeting tomorrow afternoon?", "What time"),
    ]
    let engine = LearningEngine(url: nil)
    for (request, answer) in zip(requests, answers) {
      let lesson = try #require(await engine.local(request).first)
      #expect(lesson.text(.en) == answer.0 && lesson.segments(.en).1 == answer.1)
    }
  }

  @Test func previewAndCommitOnlyUseTheLastAppointment() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      let earlier = "我们今天九点见面。"
      typing.type(earlier, composing: false)
      typing.type(KeypadIndex.code("nhtxwjdjm"), composing: true)
      typing.toggleCompact()
      let target = "你后天下午几点见面"
      let option = try #require(typing.compactShortcuts.first { $0.target == target })
      typing.replaceCompact(option, at: typing.revision)
      #expect(typing.choices.first?.text == target)
      typing.undoCompactChange(at: typing.revision)
      typing.space()
      let receipt = try #require(typing.review)
      let choice = try #require(receipt.alternatives.first { $0.text == target })
      #expect(receipt.englishFocus(for: choice) == "What time")
      #expect(typing.revise(choice, at: receipt.revision) == .applied)
      #expect(host == earlier + target)
      let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(request.text == target)
      #expect(EverydaySentence.arrangement(request)?.focus == receipt.englishFocus(for: choice))
    }
  }

  @Test func twoTimeSlotsCanBeEditedIndependentlyAndRetyped() throws {
    try session { typing, _ in
      typing.type(KeypadIndex.code("nmtwsjdhuilai"), composing: true)
      typing.toggleCompact()
      let old = typing.revision
      let morning = try #require(typing.compactShortcuts.first { $0.text == "早上" })
      typing.replaceCompact(morning, at: old)
      let nine = try #require(typing.compactShortcuts.first { $0.text == "九点" })
      typing.replaceCompact(nine, at: typing.revision)
      #expect(typing.choices.first?.text == "你明天早上九点回来")
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first?.text == "你明天早上几点回来")
      typing.replaceCompact(nine, at: typing.revision)
      typing.type(KeypadIndex.code("ma"), composing: true)
      #expect(typing.choices.first?.text == "你明天早上九点回来吗")
      typing.backspace()
      typing.backspace()
      #expect(typing.choices.first?.text == "你明天早上九点回来")
      typing.undoCompactChange(at: old)
      #expect(typing.choices.first?.text == "你明天早上九点回来")
      typing.clear()
      typing.type(KeypadIndex.code("nmtwsjdhuilai"), composing: true)
      typing.toggleCompact()
      #expect(typing.choices.first?.text == "你明天晚上几点回来")
    }
  }

  @Test func onlySafeCompleteClocksCanBypassNumericFiltering() async throws {
    try session { typing, _ in
      for prefix in ["验证码。", "12。", "https://host。", "银行卡", "hi@host。"] {
        typing.clear()
        typing.type(prefix + "你明天下午两点见面", composing: false)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
      typing.clear()
      typing.type("你明天下午两点见面。你周五几点开会", composing: false)
      #expect(typing.translationInput(at: typing.revision) == nil)
      let next = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(next.text == "你周五几点开会")
      #expect(
        EverydaySentence.arrangement(next)?.sentence == "What time is your meeting on Friday?")
      typing.paused = true
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
    let engine = LearningEngine(url: nil)
    let fragment = try #require(await engine.local(.init("你明天晚上几点修车", from: .zh, to: .en)).first)
    #expect(fragment.personal?.kind == .word && fragment.personal?.original == "明天晚上")
    #expect(fragment.text(.en) == "tomorrow evening")
    for text in ["你明天早上两点见面", "你今天下午两点不见面", "你明天下午两点见面还是三点", "你今天下午2点见面"] {
      #expect(EverydaySentence.arrangement(.init(text, from: .zh, to: .en)) == nil)
    }
  }
}
