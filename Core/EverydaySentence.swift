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

  static func alternatives(for answer: String, from: Language, to: Language) -> [RecallQuiz.Option]
  {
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
