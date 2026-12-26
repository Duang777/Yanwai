import Foundation

/// Small, deterministic patterns for offline situations. Require all parts to match.
enum EverydaySentence {
  private struct Place {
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
    Place("图书馆", "library", "図書館", "도서관"), Place("公园", "park", "公園", "공원"),
    Place("机场", "airport", "空港", "공항"), Place("博物馆", "museum", "博物館", "박물관"),
    Place("超市", "supermarket", "スーパー", "슈퍼마켓"), Place("健身房", "gym", "ジム", "헬스장"),
    Place("办公室", "office", "オフィス", "사무실"), Place("咖啡馆", "café", "カフェ", "카페"),
    Place("酒店", "hotel", "ホテル", "호텔"), Place("电影院", "movie theater", "映画館", "영화관"),
    Place("火车站", "train station", "駅", "기차역"), Place("海边", "beach", "海辺", "바닷가"),
    Place("餐厅", "restaurant", "レストラン", "식당"), Place("医院", "hospital", "病院", "병원"),
    Place("银行", "bank", "銀行", "은행"), Place("动物园", "zoo", "動物園", "동물원"),
  ]
  private static let times = [
    Place("明天下午", "tomorrow afternoon", "明日の午後", "내일 오후"),
    Place("明天早上", "tomorrow morning", "明日の朝", "내일 아침"),
    Place("今天下午", "this afternoon", "今日の午後", "오늘 오후"),
    Place("明天", "tomorrow", "明日", "내일"), Place("今天", "today", "今日", "오늘"),
    Place("周末", "this weekend", "週末", "주말에"), Place("下周", "next week", "来週", "다음 주에"),
    Place("晚上", "tonight", "今夜", "오늘 밤"), Place("", "", "", ""),
  ]

  static func alternatives(for answer: String, from: Language, to: Language) -> [RecallQuiz.Option]
  {
    let everyday = [
      Place("苹果", "apple", "りんご", "사과"), Place("咖啡", "coffee", "コーヒー", "커피"),
      Place("雨伞", "umbrella", "傘", "우산"), Place("明信片", "postcard", "はがき", "엽서"),
      Place("花朵", "flower", "花", "꽃"), Place("自行车", "bicycle", "自転車", "자전거"),
      Place("火车", "train", "電車", "기차"), Place("背包", "backpack", "リュック", "배낭"),
    ]
    let group =
      [places, times].first { group in group.contains { $0.name(to) == answer } } ?? everyday
    return group.filter { !$0.name(to).isEmpty && $0.name(to) != answer }.map {
      RecallQuiz.Option(text: $0.name(to), meaning: $0.name(from))
    }
  }

  static func match(_ request: LearningRequest) -> (sentence: String, focus: String)? {
    let text = request.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.hasSuffix("?"), !text.hasSuffix("？") else { return nil }
    let clean = text.trimmingCharacters(in: CharacterSet(charactersIn: "。.!！"))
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
