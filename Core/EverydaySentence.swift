import Foundation

/// Small, deterministic patterns for offline situations. Require all parts to match.
enum EverydaySentence {
  private struct Expression {
    let zh, en, ja, ko: String
    init(_ zh: String, _ en: String, _ ja: String, _ ko: String) {
      self.zh = zh
      self.en = en
      self.ja = ja
      self.ko = ko
    }
    func name(_ language: Language) -> String {
      switch language {
      case .zh: zh
      case .en: en
      case .ja: ja
      case .ko: ko
      }
    }
  }
  private static let places = [
    Expression("图书馆", "library", "図書館", "도서관"), Expression("公园", "park", "公園", "공원"),
    Expression("机场", "airport", "空港", "공항"), Expression("博物馆", "museum", "博物館", "박물관"),
    Expression("超市", "supermarket", "スーパー", "슈퍼마켓"), Expression("健身房", "gym", "ジム", "헬스장"),
    Expression("办公室", "office", "オフィス", "사무실"), Expression("咖啡馆", "café", "カフェ", "카페"),
    Expression("酒店", "hotel", "ホテル", "호텔"), Expression("电影院", "movie theater", "映画館", "영화관"),
    Expression("火车站", "train station", "駅", "기차역"), Expression("海边", "beach", "海辺", "바닷가"),
    Expression("餐厅", "restaurant", "レストラン", "식당"), Expression("医院", "hospital", "病院", "병원"),
    Expression("银行", "bank", "銀行", "은행"), Expression("动物园", "zoo", "動物園", "동물원"),
  ]
  private static let times = [
    Expression("明天下午", "tomorrow afternoon", "明日の午後", "내일 오후"),
    Expression("明天早上", "tomorrow morning", "明日の朝", "내일 아침"),
    Expression("今天下午", "this afternoon", "今日の午後", "오늘 오후"),
    Expression("明天", "tomorrow", "明日", "내일"), Expression("今天", "today", "今日", "오늘"),
    Expression("周末", "this weekend", "週末", "주말에"), Expression("下周", "next week", "来週", "다음 주에"),
    Expression("晚上", "tonight", "今夜", "오늘 밤"), Expression("", "", "", ""),
  ]

  private static let intentions = [
    Expression("想去", "want to go", "行きたいです", "가고 싶어요"),
    Expression("必须去", "have to go", "行かなければなりません", "가야 해요"),
    Expression("以前常去", "used to go", "よく行っていました", "자주 갔어요"),
    Expression("打算去", "plan to go", "行く予定です", "갈 계획이에요"),
  ]
  private static let activities = [
    Expression("去散步", "go for a walk", "散歩に行く", "산책하러 가다"),
    Expression("去跑步", "go for a run", "走りに行く", "달리러 가다"),
    Expression("去游泳", "go for a swim", "泳ぎに行く", "수영하러 가다"),
  ]
  private static let everyday = [
    Expression("苹果", "apple", "りんご", "사과"), Expression("咖啡", "coffee", "コーヒー", "커피"),
    Expression("雨伞", "umbrella", "傘", "우산"), Expression("明信片", "postcard", "はがき", "엽서"),
    Expression("花朵", "flower", "花", "꽃"), Expression("自行车", "bicycle", "自転車", "자전거"),
    Expression("火车", "train", "電車", "기차"), Expression("背包", "backpack", "リュック", "배낭"),
  ]

  // Match the entire arrangement before choosing tense, time and location.
  // A final question mark can change a statement into a request for confirmation.
  private static let venues = [
    ("在公司", "at the office"), ("在会议室", "in the conference room"),
    ("在地铁站", "at the subway station"), ("在机场", "at the airport"),
    ("在咖啡馆", "at the cafe"), ("在图书馆", "at the library"),
  ]

  static func substitutions(_ original: String) -> [String] {
    guard let venue = venues.first(where: { original.contains($0.0) }) else { return [] }
    return venues.filter { $0.0 != venue.0 }.map {
      original.replacingOccurrences(of: venue.0, with: $0.0)
    }
  }

  // The input decoder and the local lesson must agree about which
  // actions can follow a second-person time question.
  static let timeQuestions = [
    "开会": "is your meeting", "有空": "are you free", "方便": "works for you",
    "上班": "do you start work", "下班": "do you get off work", "起床": "are you getting up",
    "出发": "are you leaving", "出门": "are you leaving", "可以出发": "can you leave",
    "到": "will you arrive", "到公司": "will you get to the office", "到家": "will you be home",
    "回家": "will you be home", "去公司": "are you heading to the office", "回来": "will you be back",
    "见面": "are you meeting",
  ]

  /// A date and period are independently useful even when the rest of
  /// the question is outside the grammar. Never attach the whole input.
  static func timeFragment(_ request: LearningRequest) -> (term: String, english: String)? {
    guard request.source == .zh, request.target == .en, request.text.count <= 24,
      request.text.allSatisfy({ MixedInput.isHan($0) || "？?。".contains($0) }),
      !request.text.contains(where: \.isNumber),
      let subject = ["你们", "你", "您", "我们"].first(where: request.text.hasPrefix)
    else { return nil }
    let body = request.text.dropFirst(subject.count)
    guard let day = ["今天", "明天", "后天"].first(where: body.hasPrefix),
      let period = ["早上", "上午", "下午", "晚上"].first(where: body.dropFirst(day.count).hasPrefix),
      body.dropFirst(day.count + period.count).hasPrefix("几点")
    else { return nil }
    return (day + period, Schedule.englishTime(day: day, period: period))
  }

  static func arrangement(_ request: LearningRequest) -> EnglishPattern? {
    if let plan = ArrivalPlan.lesson(request) ?? WeatherPlan.lesson(request) { return plan }
    guard request.source == .zh, request.target == .en, request.text.count <= 24 else { return nil }
    if let timed = Schedule.appointmentLesson(request) { return timed }
    var rest = request.text[...]
    let question = rest.last.map { "？?".contains($0) } ?? false
    if let end = rest.last, "。.!！?？".contains(end) { rest = rest.dropLast() }
    func eat(_ word: String) -> Bool {
      guard rest.hasPrefix(word) else { return false }
      rest = rest.dropFirst(word.count)
      return true
    }
    let group = eat("我们")
    guard group || eat("你们") || eat("你") || eat("您") else { return nil }
    let day = ["今天", "明天", "后天"].first(where: eat) ?? Schedule.weekdays.keys.first(where: eat)
    let period = ["早上", "上午", "下午", "晚上"].first(where: eat)
    // Only infer a same-day period for an explicit time question.
    guard day != nil || (!group && period != nil && rest.hasPrefix("几点")) else { return nil }
    let when = Schedule.englishTime(day: day ?? "今天", period: period)
    if !group {
      switch rest {
      case "有空吗":
        return .init(
          sentence: "Are you free " + when + "?", focus: "Are you free",
          meaning: "你有空吗", tip: "这里的 free 是有空，不是免费。")
      default:
        guard eat("几点"), let predicate = timeQuestions[String(rest)] else { return nil }
        if ["回来", "到家", "回家"].contains(rest), let period {
          return .init(
            sentence: "What time " + predicate + " " + when + "?",
            focus: when, meaning: (day ?? "今天") + period,
            tip: "用 What time 问几点，把时段放在句尾。")
        }
        let leavingWork = rest == "下班"
        return .init(
          sentence: "What time " + predicate + " " + when + "?",
          focus: leavingWork ? "get off work" : "What time",
          meaning: leavingWork ? "下班" : "几点", tip: "问具体时间，用 What time 开头。")
      }
    }
    if rest == "几点见面" {
      return .init(
        sentence: "What time are we meeting " + when + "?", focus: "What time",
        meaning: "几点", tip: "用 are we meeting 询问已经约好的安排。")
    }
    guard let (place, location) = venues.first(where: { eat($0.0) }) else { return nil }
    let start: String
    let ask: Bool
    switch rest {
    case "见", "见面", "见面吗":
      ask = question || rest == "见面吗"
      start = ask ? "Are we meeting" : "We’re meeting"
    case "见吧", "见面吧":
      guard !question else { return nil }
      ask = false
      start = "Let’s meet"
    case "开会", "开会吗":
      ask = question || rest == "开会吗"
      start = ask ? "Do we have a meeting" : "We have a meeting"
    default: return nil
    }
    return .init(
      sentence: start + " " + location + " " + when + (ask ? "?" : "."),
      focus: location, meaning: place,
      tip: location.hasPrefix("in ") ? "强调在房间里，用 in。" : "约定碰面地点时，常用 at。")
  }

  static func alternatives(for answer: String, from: Language, to: Language) -> [RecallQuiz.Option]
  {
    if from == .zh, to == .en, let related = FollowUp.alternatives(for: answer) {
      return related
    }
    if from == .zh, to == .en, venues.contains(where: { $0.1 == answer }) {
      return venues.filter { $0.1 != answer }.map { .init(text: $0.1, meaning: $0.0) }
    }
    let key = WrittenAnswer.comparable(answer)
    let group = [places, times, intentions, activities].first { group in
      group.contains { WrittenAnswer.comparable($0.name(to)) == key }
    }
    // Prefer complete expressions of similar length when a custom phrase has no contrast set.
    let length = FocusText(answer, language: to).tokens.count
    if group == nil, length >= (to == .en ? 2 : 4) {
      var seen: Set<String> = [key]
      let phrases = Lesson.all.compactMap { lesson -> RecallQuiz.Option? in
        let text = lesson.segments(to).1
        guard seen.insert(WrittenAnswer.comparable(text)).inserted else { return nil }
        return RecallQuiz.Option(text: text, meaning: lesson.text(from))
      }
      return phrases.shuffled().map { option in
        (option, abs(FocusText(option.text, language: to).tokens.count - length))
      }.sorted { $0.1 < $1.1 }.prefix(4).map { $0.0 }
    }
    return (group ?? everyday).filter {
      !$0.name(to).isEmpty && WrittenAnswer.comparable($0.name(to)) != key
    }.map {
      RecallQuiz.Option(text: $0.name(to), meaning: $0.name(from))
    }
  }

  static func match(_ request: LearningRequest) -> (sentence: String, focus: String)? {
    if let schedule = Schedule.match(request) { return schedule }
    let text = request.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.hasSuffix("?"), !text.hasSuffix("？") else { return nil }
    let clean = text.trimmingCharacters(in: CharacterSet(charactersIn: "。.!！"))
    if request.source == .zh && request.target == .en {
      let purposes = [
        ("博物馆看展", "the museum to see an exhibition", "see an exhibition"),
        ("公园散步", "the park for a walk", "for a walk"),
        ("图书馆看书", "the library to read", "to read"),
        ("图书馆学习", "the library to study", "to study"),
        ("电影院看电影", "the movie theater to watch a movie", "watch a movie"),
      ]
      for (ending, english, focus) in purposes where clean.hasSuffix(ending) {
        for time in times {
          let suffix = time.en.isEmpty ? "" : " " + time.en
          if clean == "我" + time.zh + "想去" + ending || clean == time.zh + "我想去" + ending {
            return ("I want to go to " + english + suffix + ".", focus)
          }
        }
      }
    }
    guard
      let place = places.first(where: {
        request.source == .zh ? clean.hasSuffix($0.zh) : clean.contains("the " + $0.en)
      })
    else { return nil }
    for time in times {
      let suffix = time.en.isEmpty ? "" : " " + time.en
      for (verb, english, japanese, korean) in [
        ("想去", "want to go to", "に行きたいです。", "에 가고 싶어요."),
        ("要去", "am going to", "に行きます。", "에 갈 거예요."),
        ("去", "am going to", "に行きます。", "에 갈 거예요."),
      ] {
        let zh = "我" + time.zh + verb + place.zh
        let en = "I " + english + " the " + place.en + suffix + "."
        let matches =
          request.source == .zh
          ? clean == zh || clean == time.zh + "我" + verb + place.zh
          : clean == String(en.dropLast()).lowercased()
            || clean
              == String(en.dropLast()).lowercased().replacingOccurrences(of: "i am", with: "i'm")
        guard matches else { continue }
        let sentence: String
        switch request.target {
        case .zh: sentence = zh
        case .en: sentence = en
        case .ja: sentence = time.ja + place.ja + japanese
        case .ko: sentence = (time.ko.isEmpty ? "" : time.ko + " ") + place.ko + korean
        }
        return (sentence, place.name(request.target))
      }
    }
    return nil
  }
}
