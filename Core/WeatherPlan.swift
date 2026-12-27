import Foundation

/// A weather condition and a proposed outing. Only complete clauses become
/// lessons. The decoder may also offer the condition alone for staged input.
enum WeatherPlan {
  private struct Condition {
    let words: [String]
    let english: String
    let outdoor: Bool

    init(_ words: [String], _ english: String, outdoor: Bool = false) {
      self.words = words
      self.english = english
      self.outdoor = outdoor
    }
  }

  private static let intros = ["如果", "要是", "假如"]
  static func containsCondition(_ text: Substring) -> Bool {
    intros.contains(where: text.contains)
  }

  private static let dates = ["今天", "明天", "后天", "周末", "这周末"]
  private static let periods = ["上午", "下午", "早上", "晚上"]
  private static let outdoorActivities = ["散步", "跑步", "骑车", "踢球"]
  private static let conditions = [
    Condition(["下雨"], "it rains"),
    Condition(["下雪"], "it snows"),
    Condition(["不", "下雨"], "it doesn’t rain", outdoor: true),
    Condition(["不", "下雪"], "it doesn’t snow", outdoor: true),
    Condition(["天气", "好"], "the weather is nice", outdoor: true),
    Condition(["天气", "不好"], "the weather is bad"),
    Condition(["雨停了"], "the rain stops", outdoor: true),
    Condition(["降温"], "it gets colder"),
  ]
  private static let activities = [
    ("爬山", "go hiking"), ("散步", "go for a walk"), ("跑步", "go for a run"),
    ("骑车", "go for a bike ride"), ("游泳", "go swimming"), ("露营", "go camping"),
    ("踢球", "play soccer"), ("看电影", "see a movie"), ("逛街", "go shopping"),
  ]
  private static let places = [
    ("公园", "go to the park", "in the park"),
    ("海边", "go to the beach", "by the sea"),
  ]

  private struct Prefix {
    let condition: Condition
    let when: String
    let rest: Substring
  }

  private static func prefix(_ text: String) -> Prefix? {
    guard text.count <= 32, let intro = intros.first(where: text.hasPrefix) else { return nil }
    var rest = text.dropFirst(intro.count)
    let day = dates.first(where: rest.hasPrefix)
    if let day { rest = rest.dropFirst(day.count) }
    let period = periods.first(where: rest.hasPrefix)
    if let period { rest = rest.dropFirst(period.count) }
    guard let condition = conditions.first(where: { rest.hasPrefix($0.words.joined()) }) else {
      return nil
    }
    rest = rest.dropFirst(condition.words.joined().count)
    if rest.hasPrefix("的话") { rest = rest.dropFirst(2) }
    if rest.first == "，" || rest.first == "," {
      rest = rest.dropFirst().drop(while: { $0 == " " })
    }
    let when: String
    if day?.hasSuffix("周末") == true {
      guard period == nil else { return nil }
      when = " this weekend"
    } else if day == nil && period == nil {
      when = ""
    } else {
      when = " " + Schedule.englishTime(day: day ?? "今天", period: period)
    }
    return Prefix(condition: condition, when: when, rest: rest)
  }

  /// Keep any preceding sentence out of the parser. A comma belongs to the
  /// condition, not a license to discard a quotation or a subject.
  static func continuation(_ context: String) -> Conversation.Situation? {
    guard !context.isEmpty else { return nil }
    let boundary = context.lastIndex { "。！？!?\n".contains($0) }
    let start = boundary.map { context.index(after: $0) } ?? context.startIndex
    guard let parsed = prefix(String(context[start...])), parsed.rest.isEmpty else { return nil }
    return parsed.condition.outdoor ? .fairWeather : .poorWeather
  }

  static func lesson(_ request: LearningRequest) -> EnglishPattern? {
    guard request.source == .zh, request.target == .en,
      let plan = prefix(request.text)
    else { return nil }
    var rest = plan.rest
    if let end = rest.last, "。.!！".contains(end) { rest = rest.dropLast() }
    let intro = "If " + plan.condition.english + plan.when + ", "
    if rest == "就改天吧" || rest == "我们就改天吧" {
      return EnglishPattern(
        sentence: intro + "let’s do it another day.", focus: "another day",
        meaning: "改天", tip: "用 let’s 提议把计划改到另一天。")
    }
    func eat(_ term: String) -> Bool {
      guard rest.hasPrefix(term) else { return false }
      rest = rest.dropFirst(term.count)
      return true
    }
    let plural = eat("我们")
    guard plural || eat("我") else { return nil }
    _ = eat("就")
    let negative = eat("不")
    let together = !negative && plural && eat("一起")
    guard eat("去") else { return nil }
    let cancelled = negative && rest.last == "了"
    if cancelled { rest = rest.dropLast() }
    let place = places.first(where: { eat($0.0) })
    let activity = activities.first(where: { $0.0 == rest })
    let action: String
    let meaning: String
    var location = ""
    if let activity {
      if let place {
        guard outdoorActivities.contains(activity.0) else { return nil }
        location = " " + place.2
      }
      action = activity.1
      meaning = activity.0
    } else if rest.isEmpty, let place {
      action = place.1
      meaning = "去" + place.0
    } else if rest.isEmpty && cancelled {
      action = "go"
      meaning = "去"
    } else {
      return nil
    }
    let lead = plural ? "we" : "I"
    let focus = (negative ? "won’t " : "") + action
    let sentence =
      intro + lead + (negative ? " " : "’ll ") + focus + location
      + (together ? " together." : ".")
    return EnglishPattern(
      sentence: sentence, focus: focus,
      meaning: negative ? (meaning.hasPrefix("去") ? "不" : "不去") + meaning : meaning,
      tip: negative ? "won’t 表示条件成立时不会做这件事。" : "用 if 加一般现在时说条件，主句用 will 说计划。")
  }

  // Each slot consumes actual keys. Try initials and full readings word by
  // word, including a full weather word embedded in an abbreviated sentence.
  static func candidates(
    _ input: String, after context: String, in model: Conversation,
    pinned: [Int: Conversation.Word]
  ) -> [SentencePath] {
    guard (4...96).contains(input.utf8.count) else { return [] }
    let second = continuation(context) != nil
    let matcher = CompactMatcher(input, in: model, pinned: pinned)
    let word = matcher.word
    let offer = matcher.offer
    func plan(_ offset: Int) {
      for person in ["我们", "我"] {
        word(person, offset) { start in
          word("就", start) { verb in
            for action in ["不去", "一起去", "去"] where person == "我们" || action != "一起去" {
              word(action, verb) { location in
                func finish(_ end: Int) {
                  offer(end)
                  if action == "不去" { word("了", end, offer) }
                }
                if action == "不去" { word("了", location, offer) }
                for (activity, _) in activities { word(activity, location, finish) }
                for (place, _, _) in places {
                  word(place, location) { end in
                    finish(end)
                    for activity in outdoorActivities { word(activity, end, finish) }
                  }
                }
              }
            }
          }
        }
      }
    }
    func weather(_ offset: Int) {
      for condition in conditions {
        matcher.walk(condition.words[...], from: offset) { end in
          offer(end)
          plan(end)
          word("的话", end) {
            offer($0)
            plan($0)
          }
        }
      }
    }
    if second { plan(0) }
    for intro in intros {
      word(intro, 0) { start in
        weather(start)
        for date in dates {
          word(date, start) { time in
            weather(time)
            if !date.hasSuffix("周末") {
              for period in periods { word(period, time, weather) }
            }
          }
        }
      }
    }
    return matcher.matches
  }
}
