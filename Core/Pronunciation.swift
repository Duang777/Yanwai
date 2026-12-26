// Reading aids are editorial content. Never send IPA, romanization or masked text to the voice.
extension Language {
  var speechLocale: String {
    switch self {
    case .en: "en-US"
    case .zh: "zh-CN"
    case .ja: "ja-JP"
    case .ko: "ko-KR"
    }
  }

  var readingLabel: String {
    switch self {
    case .en: "美式音标"
    case .zh: "拼音"
    case .ja: "假名"
    case .ko: "韩语辅助读音"
    }
  }
}

extension Lesson {
  private struct Reading {
    let ipa, pinyin, kana, korean, tip: String
    init(_ ipa: String, _ pinyin: String, _ kana: String, _ korean: String, _ tip: String) {
      self.ipa = ipa
      self.pinyin = pinyin
      self.kana = kana
      self.korean = korean
      self.tip = tip
    }
  }

  func reading(_ language: Language) -> String? {
    if let personal { return language == personalTarget ? personal.reading : nil }
    guard let row = Self.readings[id] else { return nil }
    switch language {
    case .en: return "/\(row.ipa)/"
    case .zh: return row.pinyin
    case .ja: return row.kana
    case .ko: return row.korean
    }
  }

  func teachingNote(_ language: Language) -> String {
    switch (language, id) {
    case (.en, _): return Self.readings[id]?.tip ?? note
    case (.ja, "bill"), (.ja, "coffee"): return "払う读作 はらう。私が 突出「由我来」，句尾的 よ 带有告诉对方的语气。"
    case (.ko, "bill"), (.ko, "coffee"): return "내다 在这里是付钱。낼게요 的 게 读得像 께，表示主动承担。"
    case (.ja, "task"): return "私が 强调由我来做。やります 是「做」的礼貌说法。"
    case (.ko, "task"): return "제가 是自谦的「我」。할게요 的 게 读得像 께，用来主动接下任务。"
    case (.zh, "bill"): return "说到结账时，「我来吧」就是主动请客。想说得更直接，可以说「这顿我请」。"
    case (.zh, "hi"): return "「你」和「好」都是三声。连读时，前一个三声通常读成二声。"
    default: return note
    }
  }

  // Broad American IPA, citation-tone pinyin, Japanese kana and learner-oriented Korean sound cues.
  private static let readings: [String: Reading] = [
    "bill": Reading(
      "ɪts ɑn miː", "wǒ lái ba", "ここは わたしが はらうよ", "je-ga nael-kke-yo",
      "买单时把重音放在 me。换掉句首就能请别的东西，比如 Coffee’s on me."),
    "task": Reading(
      "aɪl teɪk ker əv ɪt", "wǒ lái ba", "わたしが やります", "je-ga hal-kke-yo",
      "take care of 在这里是「负责处理」。把 of 轻读成 /əv/，接着连到 it。"),
    "first": Reading(
      "aɪl ɡoʊ fɝːst", "wǒ lái ba", "わたしが さきに やるね", "je-ga meon-jeo hal-kke-yo",
      "轮流做事时用 go first。重读 first，结尾的 /st/ 不要加元音。"),
    "fault": Reading(
      "ɪts ɑn miː", "shì wǒ de cuò", "わたしの ミスです", "je jal-mo-si-e-yo",
      "说起失误时，on me 表示责任在我。想避免歧义，可以说 That’s my fault."),
    "coffee": Reading(
      "ˈkɑːfiz ɑn miː", "kāfēi wǒ qǐng", "コーヒーは わたしが はらうよ", "keo-pi-neun je-ga nael-kke-yo",
      "Coffee’s 是 Coffee is 的缩写，末尾读 /z/。午餐我请可以说 Lunch is on me."),
    "near": Reading(
      "aɪm ˈɔːlmoʊst ðer", "wǒ kuài dào le", "もうすぐ つくよ", "geo-ui da wa-sseo-yo",
      "almost there 表示快到了。读 there 时舌尖轻触上下齿之间，带着声音读 /ð/。"),
    "way": Reading(
      "aɪm ɑn maɪ weɪ", "wǒ zài lùshang le", "いま むかってるよ", "ji-geum ga-neun jung-i-e-yo",
      "on my way 表示已出发。要说去哪儿，可以接 to，比如 on my way to work。"),
    "slow": Reading(
      "teɪk jɚ taɪm", "mànmàn lái", "ゆっくりで いいよ", "cheon-cheon-hi ha-se-yo",
      "让对方不必着急，轻读 your，拉长 time 里的双元音 /aɪ/。"),
    "either": Reading(
      "ˈiːðɚ wɝːks fɚ miː", "wǒ dōu kěyǐ", "どっちでも いいよ", "dul da gwaen-cha-na-yo",
      "两个选项都可以时用 either。第一个音节也常读成 /aɪ/。"),
    "any": Reading(
      "ˈeniθɪŋ wɝːks fɚ miː", "wǒ dōu kěyǐ", "なんでも いいよ", "mwo-deun-ji gwaen-cha-na-yo",
      "让对方随便选。thing 的 /θ/ 轻轻送气，结尾是鼻音 /ŋ/。"),
    "work": Reading(
      "θæŋks fɚ jɚ hɑːrd wɝːk", "xīnkǔ le", "おつかれさま です", "su-go-ha-syeot-sseum-ni-da",
      "感谢对方付出的努力。把 for your 读轻，让 hard work 更突出。"),
    "leave": Reading(
      "aɪl hed aʊt fɝːst", "wǒ xiān zǒu le", "おさきに しつれいします",
      "meon-jeo deu-reo-ga bo-get-sseum-ni-da",
      "head out 表示离开。把 head 结尾的 /d/ 连到 out 的 /aʊ/。"),
    "leaveCasual": Reading(
      "aɪm ˈhedɪŋ aʊt", "wǒ xiān zǒu le", "さきに かえるね", "na meon-jeo gal-kke",
      "和朋友说自己要走了。heading 的第一个音节重读，尾音 /ŋ/ 收住。"),
    "hi": Reading(
      "həˈloʊ", "nǐ hǎo", "こんにちは", "an-nyeong-ha-se-yo",
      "重音在后半段，开头的 /ə/ 要短而轻，结尾的 /oʊ/ 收圆嘴唇。"),
    "morning": Reading(
      "ɡʊd ˈmɔːrnɪŋ", "zǎoshang hǎo", "おはよう ございます", "jo-eun a-chi-mi-e-yo",
      "good 的 /ʊ/ 短一些。morning 重读第一个音节，结尾只发鼻音。"),
    "night": Reading(
      "ɡʊd naɪt", "wǎn’ān", "おやすみなさい", "jal ja-yo",
      "睡前或晚上告别时用。读 night 时从 /a/ 滑到 /ɪ/，最后轻收 /t/。"),
    "bye": Reading(
      "siː juː", "zàijiàn", "またね", "tto bwa-yo",
      "see you 常用于道别。接时间就能约下次，比如 See you tomorrow."),
    "thanks": Reading(
      "θæŋk juː", "xièxie", "ありがとうございます", "gam-sa-ham-ni-da",
      "thank 开头的 /θ/ 要让气流从齿间通过。和朋友也可以直接说 Thanks."),
    "ok": Reading(
      "noʊ ˈprɑːbləm", "méi wèntí", "だいじょうぶ です", "mun-je-eop-sseo-yo",
      "可以答应请求，也可以回应感谢。problem 重读第一个音节。"),
    "sorry": Reading(
      "aɪm ˈsɑːri", "duìbuqǐ", "ごめんなさい", "mi-an-hae-yo",
      "道歉时可以接原因。比如 I’m sorry I’m late. 重读 sorry 的第一个音节。"),
    "meet": Reading(
      "ɑːr juː friː təˈdeɪ", "jīntiān yǒu kòng ma", "きょう あいてる", "o-neul si-gan i-sseo-yo",
      "这里 free 是有空。把 today 换成 tonight，就能问今晚有没有空。"),
    "time": Reading(
      "ˈmeɪbi əˈnʌðɚ taɪm", "gǎitiān ba", "また こんどね", "da-eu-me bwa-yo",
      "推迟邀约时用。another 的重音在中间，开头轻读 /ə/。"),
    "wait": Reading(
      "weɪt fɚ miː", "děngdeng wǒ", "ちょっと まって", "jom gi-da-ryeo jwo",
      "wait for 后面接要等的人。for 轻读，突出 me。"),
    "late": Reading(
      "aɪm leɪt", "wǒ chídào le", "おくれました", "je-ga neu-jeo-sseo-yo",
      "late 表示迟到。还在路上、预计会晚到时，可以说 I’m running late."),
    "price": Reading(
      "haʊ mʌtʃ ɪz ɪt", "duōshao qián", "いくら ですか", "eol-ma-ye-yo",
      "问价格时把 much 的 /tʃ/ 和 is 连起来。复数商品可以问 How much are they?"),
    "miss": Reading(
      "aɪ mɪs juː", "wǒ xiǎng nǐ", "あいたい", "bo-go si-peo-yo",
      "miss 在这里是想念。元音 /ɪ/ 短促，注意和长音 /iː/ 区分。"),
    "love": Reading(
      "aɪ lʌv juː", "wǒ ài nǐ", "あいしてる", "sa-rang-hae-yo",
      "读 love 的 /v/ 时，上齿轻触下唇并让声带振动。"),
    "tomorrow": Reading(
      "siː juː təˈmɑːroʊ", "míngtiān jiàn", "また あした", "nae-il bwa-yo",
      "道别时用。tomorrow 重读第二个音节，开头的 /tə/ 要轻。"),
  ]
}
