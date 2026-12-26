import Foundation

enum Language: String, CaseIterable, Identifiable {
  case zh = "zh-Hans"
  case en = "en"
  case ja = "ja"
  case ko = "ko"
  var id: String { rawValue }
  var name: String {
    switch self {
    case .zh: return "中文"
    case .en: return "英语"
    case .ja: return "日语"
    case .ko: return "韩语"
    }
  }
  var other: Self { self == .zh ? .en : .zh }
}

struct Lesson: Identifiable {
  let id, intent, chinese, english, japanese, korean, note: String

  let personal: PersonalLesson?
  let personalTarget: Language?

  // Brackets identify the reusable expression, not a machine-inferred token range.
  func segments(_ lang: Language) -> (String, String, String) {
    let raw: String
    switch lang {
    case .zh: raw = chinese
    case .en: raw = english
    case .ja: raw = japanese
    case .ko: raw = korean
    }
    if let personal { return lang == personalTarget ? personal.parts() : ("", raw, "") }
    guard let a = raw.firstIndex(of: "["), let b = raw.lastIndex(of: "]"), a < b else {
      return ("", raw, "")
    }
    return (
      String(raw[..<a]), String(raw[raw.index(after: a)..<b]), String(raw[raw.index(after: b)...])
    )
  }

  func text(_ lang: Language, hidden: Bool = false) -> String {
    let (head, focus, tail) = segments(lang)
    return head + (hidden ? "____" : focus) + tail
  }

  static let all = [
    Lesson(
      "bill", "买单", "[我来吧]", "It’s [on me].", "ここは[私が払う]よ。", "제가 [낼게요].",
      "主动请客，用 on me。日语的 払う（はらう）和韩语的 내다 在这里都指付钱。"),
    Lesson(
      "task", "接任务", "[我来吧]", "I’ll [take care of it].", "私が[やります]。", "제가 [할게요].",
      "主动把事情接过来。take care of 后面也可以直接说具体的任务。"),
    Lesson(
      "first", "先上场", "[我来吧]", "I’ll [go first].", "私が[先に]やるね。", "제가 [먼저] 할게요.",
      "轮流做一件事时，先に（さきに）和 먼저 都是「先」。"),
    Lesson(
      "fault", "担责", "是[我的错]", "It’s [on me].", "私の[ミス]です。", "제 [잘못]이에요.",
      "说起失误时，这句是在承担责任。也可以直接说 That’s my fault."),
    Lesson(
      "coffee", "请客", "咖啡[我请]", "Coffee’s [on me].", "コーヒーは[私が払う]よ。", "커피는 제가 [낼게요].",
      "把请客的东西放在 on me 前面，换成 lunch 或 dinner 也可以。"),
    Lesson(
      "near", "赴约", "我[快到了]", "I’m [almost there].", "[もうすぐ]着くよ。", "[거의 다] 왔어요.",
      "快到目的地时用 almost there。韩语的 왔어요 虽然是过去式，在这里可以表示快到了。"),
    Lesson(
      "way", "赴约", "我[在路上]了", "I’m [on my way].", "今[向かってる]よ。", "지금 [가는 중]이에요.",
      "已经出发，但未必快到了。가는 중 表示正在去的路上。"),
    Lesson(
      "slow", "安慰", "[慢慢来]", "[Take your time].", "[ゆっくり]でいいよ。", "[천천히] 하세요.",
      "给对方留足时间。ゆっくり 和 천천히 都有慢慢来的意思。"),
    Lesson(
      "either", "二选一", "我[都可以]", "[Either] works for me.", "[どっちでも]いいよ。", "[둘 다] 괜찮아요.",
      "两种方案都可以。超过两种选择时，试试 anything works for me。"),
    Lesson(
      "any", "随和", "我[都可以]", "[Anything] works for me.", "[何でも]いいよ。", "[뭐든지] 괜찮아요.",
      "让对方放心选。I don’t care 在这里有时听起来比较冷淡。"),
    Lesson(
      "work", "下班", "[辛苦了]", "[Thanks for your hard work].", "[お疲れさま]です。", "[수고하셨습니다].",
      "日本同事常用 お疲れさまです 打招呼。韩语对长辈或上级要留意场合。"),
    Lesson(
      "leave", "同事", "我[先走了]", "I’ll [head out] first.", "[お先に]失礼します。", "[먼저] 들어가 보겠습니다.",
      "先离开工作场合时比较礼貌的说法。"),
    Lesson(
      "leaveCasual", "朋友", "我[先走了]", "I’m [heading out].", "[先に]帰るね。", "나 [먼저] 갈게.",
      "熟人间的随意表达。韩语 갈게 适合关系亲近的朋友。"),
    Lesson("hi", "问候", "[你好]", "[Hello]!", "[こんにちは]。", "[안녕하세요].", "こんにちは 结尾的 は 读作 wa，常用在白天。"),
    Lesson(
      "morning", "早起", "[早上好]", "[Good morning]!", "[おはよう]ございます。", "[좋은 아침]이에요.",
      "和亲近的日本朋友可以直接说 おはよう。"),
    Lesson(
      "night", "睡前", "[晚安]", "[Good night].", "[おやすみ]なさい。", "[잘 자요].", "临睡前的道别。亲近的朋友可以说 おやすみ。"),
    Lesson("bye", "道别", "[再见]", "[See you]!", "[またね]。", "[또 봐요].", "适合还会再见的朋友。"),
    Lesson(
      "thanks", "感谢", "[谢谢]", "[Thank you].", "[ありがとう]ございます。", "[감사합니다].",
      "英语口语可以简化为 Thanks。日语对朋友可以说 ありがとう。"),
    Lesson("ok", "回应", "[没问题]", "[No problem].", "[大丈夫]です。", "[문제없어요].", "用来答应请求，也可以回应感谢。"),
    Lesson("sorry", "道歉", "[对不起]", "I’m [sorry].", "[ごめんなさい]。", "[미안해요].", "需要更正式地致歉时，韩语可用 죄송합니다。"),
    Lesson(
      "meet", "约时间", "今天[有空]吗", "Are you [free] today?", "今日、[空いてる]？", "오늘 [시간 있어요]?",
      "这里 free 是有空。日语 空いてる 读作 あいてる。"),
    Lesson(
      "time", "改约", "[改天吧]", "Maybe [another time].", "[また今度]ね。", "[다음에] 봐요.",
      "婉转地推迟邀约。想确定下次时间的话，记得再提一个日期。"),
    Lesson(
      "wait", "等人", "[等等我]", "[Wait for] me!", "ちょっと[待って]！", "좀 [기다려 줘]!", "熟人间的请求。对陌生人用更礼貌的说法。"),
    Lesson(
      "late", "迟到", "我[迟到了]", "I’m [late].", "[遅れました]。", "제가 [늦었어요].",
      "还在路上、预计会迟到时，可以说 I’m running late."),
    Lesson("price", "购物", "[多少]钱", "[How much] is it?", "[いくら]ですか。", "[얼마]예요?", "指着一件商品问价格时就能用。"),
    Lesson(
      "miss", "想念", "我[想你]", "I [miss] you.", "[会いたい]。", "[보고 싶어요].", "日语和韩语的常用说法都包含「想见你」的意思。"),
    Lesson(
      "love", "告白", "我[爱你]", "I [love] you.", "[愛してる]。", "[사랑해요].", "日语 愛してる 语气很重。日常表达喜欢也可以说 好きだよ。"),
    Lesson(
      "tomorrow", "道别", "[明天]见", "See you [tomorrow].", "また[明日]。", "[내일] 봐요.", "また明日（またあした）是很日常的道别。"
    ),
  ]

  private init(
    _ id: String, _ intent: String, _ zh: String, _ en: String, _ ja: String, _ ko: String,
    _ note: String
  ) {
    personal = nil
    personalTarget = nil
    self.id = id
    self.intent = intent
    chinese = zh
    english = en
    japanese = ja
    korean = ko
    self.note = note
  }

  static func normalize(_ text: String) -> String {
    text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
  }

  private static let index = Dictionary(
    uniqueKeysWithValues: Language.allCases.map { lang in
      (lang, Dictionary(grouping: all) { normalize($0.text(lang)) })
    })
  private static let aliases = [
    "谢谢你": "谢谢", "早安": "早上好", "hi": "hello", "thanks": "thankyou", "快到了": "我快到了",
  ]

  static func find(_ input: String, from source: Language) -> [Lesson] {
    let key = normalize(input)
    guard !key.isEmpty else { return [] }
    return index[source]?[aliases[key] ?? key] ?? []
  }
}

struct Card: Codable, Identifiable, Equatable {
  let lessonID: String
  let personal: PersonalLesson?
  let source, target: String
  var id: String { [lessonID, source, target].joined(separator: "/") }
  var lesson: Lesson? {
    if let personal {
      guard personal.valid else { return nil }
      return Lesson(personal: personal, from: from, to: to, id: lessonID)
    }
    return Lesson.all.first { $0.id == lessonID }
  }
  var from: Language { Language(rawValue: source) ?? .zh }
  var to: Language { Language(rawValue: target) ?? .en }
  var history: ReviewHistory?
  var successes = 0
  var due = Date.distantPast

  init(_ lesson: Lesson, from: Language, to: Language) {
    personal = lesson.personal
    lessonID = lesson.id
    source = from.rawValue
    target = to.rawValue
  }

  mutating func review(recalled: Bool, now: Date = .now) {
    let days = [1, 3, 7, 14, 30]
    let level = min(max(0, successes), days.count - 1)
    let interval = recalled ? Double(days[level]) * 86400 : 600
    successes = recalled ? level + 1 : 0
    due = now.addingTimeInterval(interval)
  }
}
