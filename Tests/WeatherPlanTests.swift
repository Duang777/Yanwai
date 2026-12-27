import Foundation
import Testing

@testable import YanwaiCore

extension ConversationTests {
  private var weatherEngine: LearningEngine {
    LearningEngine(
      url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite"))
  }

  private func draftWeather(_ spelling: String, _ typing: InputSession, numeric: Bool) {
    for key in numeric ? KeypadIndex.code(spelling) : spelling {
      typing.type(String(key), composing: true)
      if typing.pinyin.count == 4 { typing.toggleCompact() }
    }
  }

  @Test func weatherLessonsKeepBothHalvesOfTheSentence() async throws {
    let engine = weatherEngine
    for (head, tail, condition, action, english, focus) in [
      (
        "rgmtxy", "wmjbqpsl", "如果明天下雨", "我们就不去爬山了",
        "If it rains tomorrow, we won’t go hiking.", "won’t go hiking"
      ),
      (
        "rgmttqh", "wmjyqqgysb", "如果明天天气好", "我们就一起去公园散步",
        "If the weather is nice tomorrow, we’ll go for a walk in the park together.",
        "go for a walk"
      ),
    ] {
      var committed = [LearningRequest]()
      try session { typing, _ in
        var writes = [String]()
        typing.insert = { writes.append($0) }
        for numeric in [true, false] {
          for separator in [nil, "", "，", ","] as [String?] {
            typing.clear()
            writes = []
            if let separator {
              draftWeather(head, typing, numeric: numeric)
              #expect(typing.choices.first?.text == condition && writes.isEmpty)
              if separator.isEmpty {
                typing.space()
              } else {
                typing.type(separator, composing: false)
              }
              #expect(writes == [condition + separator])
              let first = typing.revision
              #expect(typing.predictions.first == action)
              draftWeather(tail, typing, numeric: numeric)
              #expect(typing.localRequest(at: first, from: .zh, to: .en) == nil)
              #expect(typing.choices.first?.text == action)
              #expect(writes.count == 1)
            } else {
              draftWeather(head + tail, typing, numeric: numeric)
              #expect(typing.choices.first?.text == condition + action && writes.isEmpty)
            }
            #expect(typing.repairQuery() == nil)
            typing.space()
            let expected = condition + (separator ?? "") + action
            #expect(writes.joined() == expected && typing.recent == expected)
            #expect(typing.suggestions(from: .zh).isEmpty)
            if action.contains("一起") {
              #expect(typing.translationInput(at: typing.revision) == nil)
            }
            let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
            #expect(request.text == expected)
            committed.append(request)
          }
        }
      }
      for request in committed {
        let lesson = try #require(await engine.local(request).first)
        #expect(
          lesson.personal?.isVerifiedPattern == true && lesson.personal?.original == request.text)
        #expect(lesson.text(.en) == english && lesson.segments(.en).1 == focus)
        #expect(lesson.reading(.en) != nil)
      }
    }
  }

  @Test func weatherReplayUsesOnlyLiveCandidates() async throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Tools/CompactWeatherReplay.tsv")
    let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    let answers = [
      "If it snows the day after tomorrow, we won’t go camping.",
      "If the weather is nice today, we’ll go for a walk by the sea together.",
      "If it doesn’t rain the day after tomorrow, we’ll go swimming.",
      "If the weather is bad this weekend, we’ll see a movie.",
      "If the weather is nice tomorrow, we’ll go for a run in the park together.",
      "If it snows the day after tomorrow, we won’t play soccer.",
      "If it rains today, we won’t go for a walk in the park.",
      "If it rains tomorrow afternoon, we won’t go camping.",
      "If it doesn’t snow the day after tomorrow, we’ll go hiking together.",
      "If it gets colder tomorrow, I won’t go swimming.",
      "If the weather is nice tomorrow, we’ll go for a bike ride together.",
      "If it rains today, we’ll see a movie.",
    ]
    try #require(answers.count == rows.count)
    let engine = weatherEngine
    for numeric in [true, false] {
      var requests = [LearningRequest]()
      try session { typing, _ in
        typing.learnNineKeys = false
        for row in rows {
          let fields = row.split(separator: "\t")
          let spelling = String(fields[0])
          let target = String(fields[1])
          typing.clear()
          draftWeather(spelling, typing, numeric: numeric)
          let choice = try #require(
            typing.choices.prefix(numeric ? 3 : 1).first { $0.text == target }, "\(row)")
          #expect(choice.consumed == typing.pinyin.count && typing.recent.isEmpty)
          for path in typing.compactPaths {
            let form = path.parts.map(\.spelling).joined()
            #expect((numeric ? KeypadIndex.code(form) : form) == typing.pinyin)
          }
          typing.select(choice)
          let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
          #expect(request.text == target)
          requests.append(request)
        }
      }
      for (request, answer) in zip(requests, answers) {
        let lesson = try #require(await engine.local(request).first)
        #expect(lesson.personal?.isVerifiedPattern == true)
        #expect(lesson.text(.en) == answer)
      }
    }
  }

  @Test func weatherPredictionIsExplicitReversibleAndBoundToItsContext() throws {
    try session { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.endContextLength = { host.utf16.count }
      typing.delete = { host.removeLast() }
      let prefix = "如果今天下雨，"
      typing.type(prefix, composing: false)
      let first = typing.revision
      let cancelled = "我们就不去爬山了"
      #expect(typing.predictions.first == cancelled && host == prefix)
      typing.type("wmjb", composing: true)
      #expect(typing.keyedPredictions.contains(cancelled) && host == prefix)
      typing.acceptKeyedPrediction(cancelled, at: first)
      #expect(host == prefix)
      typing.acceptKeyedPrediction(cancelled, at: typing.revision)
      #expect(host == prefix + cancelled)
      let receipt = try #require(typing.review)
      let revised = try #require(receipt.alternatives.first { $0.text == "我们就不去了" })
      #expect(receipt.englishFocus(for: revised) == "won’t go")
      #expect(typing.revise(revised, at: receipt.revision) == .applied)
      #expect(host == prefix + revised.text)
      #expect(typing.localRequest(at: receipt.revision, from: .zh, to: .en) == nil)
      let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(WeatherPlan.lesson(request)?.sentence == "If it rains today, we won’t go.")
      typing.clear()
      typing.type(prefix, composing: false)
      let previous = host
      typing.type(KeypadIndex.code("wmjb"), composing: true)
      #expect(typing.keyedPredictions.contains(cancelled))
      typing.space()
      #expect(host != previous + cancelled)
      typing.clear()
      typing.type(prefix, composing: false)
      host = "其他内容"
      typing.predict(cancelled, at: typing.revision)
      #expect(host == "其他内容")
    }
  }

  @Test func weatherPreferencesOnlyRerankExplicitPlansInTheSameSituation() throws {
    try session { typing, defaults in
      typing.matchesHost = { _ in true }
      typing.rememberPairs = true
      let movie = "我们就去看电影"
      for prefix in ["如果明天下雨", "要是后天下雪，"] {
        typing.clear()
        typing.type(prefix, composing: false)
        #expect(typing.predictions.contains(movie))
        typing.predict(movie, at: typing.revision)
        #expect(typing.recent == prefix + movie)
      }
      let saved = try #require(defaults.data(forKey: PredictionMemory.key))
      #expect(!String(decoding: saved, as: UTF8.self).contains("电影"))
      typing.clear()
      typing.type("如果今天下雨，", composing: false)
      #expect(typing.predictions.first == movie)
      typing.clear()
      typing.type("如果今天不下雨，", composing: false)
      #expect(typing.predictions.first == "我们就一起去公园散步")
      typing.resetPairs()
      typing.clear()
      typing.type("如果今天下雨，", composing: false)
      #expect(typing.predictions.first == "我们就不去爬山了")
      typing.predictionsEnabled = false
      #expect(typing.predictions.isEmpty)
    }
  }

  @Test func literalLettersAndPriorClausesSurviveWeatherEdits() throws {
    try session { typing, _ in
      let code = KeypadIndex.code("rgmt") + "xy" + KeypadIndex.code("wmjbqpsl")
      typing.type(code, composing: true)
      typing.toggleCompact()
      #expect(typing.choices.first?.text == "如果明天下雨我们就不去爬山了")
      #expect(!typing.compactShortcuts.contains { $0.text == "下雪" })
      #expect(
        typing.compactPaths.allSatisfy {
          NineKey.matches($0.parts.map(\.spelling).joined(), mask: code)
        })
      typing.clear()
      typing.type("今天我在公司。", composing: false)
      draftWeather("rgmttqhwmjyqqgysb", typing, numeric: true)
      let run = try #require(typing.compactShortcuts.first { $0.text == "跑步" })
      typing.replaceCompact(run, at: typing.revision)
      typing.space()
      #expect(typing.recent == "今天我在公司。如果明天天气好我们就一起去公园跑步")
      let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(WeatherPlan.lesson(request)?.focus == "go for a run")
      typing.backspace()
      #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      typing.type("步", composing: false)
      let restored = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(restored == request)
    }
  }

  @Test func changeWeatherWithoutChangingTheDecision() throws {
    try session { typing, _ in
      draftWeather("rgmtxywmjbqpsl", typing, numeric: true)
      let snow = try #require(typing.compactShortcuts.first { $0.text == "下雪" })
      let revision = typing.revision
      typing.replaceCompact(snow, at: revision)
      #expect(typing.choices.first?.text == "如果明天下雪我们就不去爬山了")
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first?.text == "如果明天下雨我们就不去爬山了")
      typing.replaceCompact(snow, at: revision)
      #expect(typing.choices.first?.text == "如果明天下雨我们就不去爬山了")
      typing.replaceCompact(snow, at: typing.revision)
      typing.backspace()
      typing.type("5", composing: true)
      typing.space()
      let request = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(WeatherPlan.lesson(request)?.sentence == "If it snows tomorrow, we won’t go hiking.")
      typing.type("。如果明天不下雨，我们就去爬山。", composing: false)
      let updated = try #require(typing.localRequest(at: typing.revision, from: .zh, to: .en))
      #expect(
        WeatherPlan.lesson(updated)?.sentence == "If it doesn’t rain tomorrow, we’ll go hiking.")
    }
  }

  @Test func weatherDoesNotInventAPlanOrOverridePrivacy() async throws {
    let engine = weatherEngine
    for text in [
      "如果明天下雨", "如果明天下雨我们就", "如果明天下雨，我们就不去",
      "他说如果明天下雨我们就不去爬山了", "他说，如果明天下雨，我们就去爬山",
      "如果明天下雨我们就不去爬山了吗", "如果明天下雨，我们就不去爬山了？",
      "如果明天下雨，我们就不去爬山了还是去", "如果明天下雨，我们就不会不去爬山",
      "如果明天下雨，难道我们就不去了", "如果明天下雨，我们就去爬山，我不同意",
      "如果明天下雨，我们就不去爬山了。你呢", "如果明天气温22度我们就去爬山",
    ] {
      let request = LearningRequest(text, from: .zh, to: .en)
      #expect(WeatherPlan.lesson(request) == nil)
      let items = await engine.local(request)
      #expect(items.allSatisfy { $0.personal?.kind == .word }, "\(text)")
    }
    try session { typing, _ in
      for prefix in ["密码。", "验证码。", "123。", "hello@sample。", "https://example。"] {
        typing.clear()
        typing.type(prefix + "如果明天天气好，", composing: false)
        #expect(typing.predictions.isEmpty)
        typing.type("我们就一起去爬山", composing: false)
        #expect(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
      }
      typing.clear()
      typing.type("他说，如果明天下雨", composing: false)
      #expect(!typing.predictions.contains("我们就不去爬山了"))
      typing.clear()
      typing.type("如果明天下雨，我快到了", composing: false)
      #expect(typing.suggestions(from: .zh).isEmpty)
      typing.clear()
      typing.type("如果明天下雨", composing: false)
      typing.paused = true
      #expect(typing.predictions.isEmpty)
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("如果明天下雨", composing: false)
      #expect(
        typing.predictions.isEmpty
          && typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    }
  }
}
