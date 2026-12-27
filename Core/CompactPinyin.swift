import Foundation

extension Conversation {
  /// Keep hybrid spellings out of the digit index. Collisions among
  /// short letter groups are already frequent with nine keys.
  func letterBlends(for text: String) -> [String] {
    guard let dotted = syllables[text] else { return [] }
    let pieces = dotted.split(separator: ".")
    guard (2...4).contains(pieces.count) else { return [] }
    return (1..<((1 << pieces.count) - 1)).map { mask in
      var spelling = ""
      for (index, part) in pieces.enumerated() {
        spelling += mask & (1 << index) == 0 ? part.prefix(1) : part
      }
      return spelling
    }
  }

  /// Use a separate index so short ambiguous codes never crowd out full pinyin.
  /// All entries still point to the same grammar and reviewed phrase graph.
  func compactModel() -> Conversation {
    var result = self
    result.readings = [:]
    result.digits = [:]
    let words = readings.values.joined().sorted {
      let left = Self.common[$0.text] ?? 0
      let right = Self.common[$1.text] ?? 0
      if left != right { return left > right }
      if $0.text != $1.text { return $0.text < $1.text }
      if $0.tag != $1.tag { return $0.tag < $1.tag }
      return $0.spelling < $1.spelling
    }
    var seen = Set<Word>()
    for word in words {
      for form in [initials[word.text], word.spelling].compactMap({ $0 }) {
        let token = Word(text: word.text, spelling: form, tag: word.tag)
        guard seen.insert(token).inserted else { continue }
        result.readings[form, default: []].append(token)
        result.digits[KeypadIndex.code(form), default: []].append(token)
      }
    }
    // Exact and initial spellings keep their existing tie-break order.
    for word in words {
      for spelling in letterBlends(for: word.text) {
        let token = Word(text: word.text, spelling: spelling, tag: word.tag)
        if seen.insert(token).inserted { result.readings[spelling, default: []].append(token) }
      }
    }
    return result
  }

  // Short input has many more collisions than full pinyin. Give ordinary
  // word pairs a stronger vote than a generic class transition.
  private static let collocations: [String: Set<String>] = {
    var map = [String: Set<String>]()
    for (left, right) in [
      ("我 你 我们 你们 他 她", "打算 想 想去 正在 马上 已经 等会 等会儿 准备 明天 今天 晚上 现在"),
      ("博物馆", "看展 见 见面 门口"),
      ("我 你 他 她", "在 在路上 想去 要去 现在"),
      ("想去 要去", "博物馆 公园 学校 上海 北京 广州 深圳"),
      ("等会 等会儿 明天 现在", "在 到 去"),
      ("公司", "见面 门口 开会 等你"),
      ("机场 地铁站 酒店 医院 学校 车站 火车站", "等你 等我 接我 接你"),
      ("已经 刚刚 刚", "到 赶到 到达 到了 到家 到公司 下班"),
      ("你 我 我们 他 她", "昨天 前天 周末 这周 下周"),
      ("几点 什么时候", "有空 方便 出发 下班 上班 开始 结束"),
      ("中午 下午 晚上 上午 早上", "一起 一起去 在 有空 方便"),
      ("打算 想 准备", "去 出发 什么时候"),
      ("现在 已经", "在 到 还在 还没"),
      ("等会 一会儿 晚上 早上", "回家 回来 去公司"),
      ("帮我 帮忙 请你", "问 查 看 取 订 买 拿"),
      ("问 查 看 试", "一下 看看"),
      ("请 麻烦 麻烦你 帮我", "把 发给我 发个"),
      ("把", "地址 文件 资料 邮件 照片 链接 会议"),
      ("地址 文件 资料 邮件 照片 链接", "发给我 发给 发 发给你"),
      ("正在 在忙", "开会 上班 忙 吃饭 工作 学习 做 看书 聊天"),
      ("做 弄 干", "什么"),
      ("到 赶到 去", "北京 上海 杭州 广州 机场 公司 医院"),
      ("下午 上午 晚上 早上", "在哪里 在哪 哪儿"),
      ("在哪里 在哪 哪儿", "见面 集合 碰面 吃饭 等我"),
      ("公司 办公室 酒店 学校", "楼下 楼上 附近 门口"),
      ("公园 图书馆 书店 自习室", "看书 学习"),
      ("晚点 稍后", "回复 联系 给 发"),
      ("下班 放学 开会 开完会 吃完饭", "后 之后 以后"),
      ("后 之后 以后", "一起 一起去 再 先"),
      ("麻烦 麻烦你 麻烦您 请", "帮我 帮忙 问一下"),
      ("帮我 请你 请您", "查一下 确认一下 问一下 看一下 发个"),
      ("晚点 一会儿 稍后 下班", "回复你 联系你 联系我 回电话"),
      ("发个 发一份", "邮件 消息 定位 链接"),
      ("文件 邮件 消息 照片 地址", "给"),
      ("现在 你现在", "在哪里 在哪 在哪儿"),
      ("马上", "就 到 到家 过去 回来 出发"),
      ("就", "到 到了 来 回来 回家"),
      ("联系 告诉 回复 等 见 找 给 发给", "我 你 您 他 她"),
      ("晚点 稍后 回头 马上", "联系 回复 打电话 给 给你 回电话"),
      ("周末 明天 今天 后天 晚上 我们", "一起 一起去"),
      ("上午 早上", "九点 八点 十点"),
      ("几点", "下班 上班 到 到公司 到家 开会 出发 见面 回来"),
      ("明天 今天 你", "几点 什么时候 有空"),
      ("下午", "三点 两点 四点"),
      ("七点 六点 八点", "起床 出门 出发"),
      ("可以 能 什么时候", "到家 到公司 见面 回来 回家"),
      ("我想 想 想去 一起去 去", "公园 博物馆 电影院 公司 酒店 地铁站 上海 北京"),
      ("公园 海边", "散步 跑步 玩 见面"),
      ("上海 北京 深圳 广州 杭州", "旅游 出差 工作"),
      ("在 到 地铁站 酒店 公司 学校 机场", "门口 附近 见面 集合"),
      ("门口 附近", "见 见面 等我 等你 碰面"),
      ("在 去 到", "公司 学校 家里 酒店 会议室"),
      ("公司 会议室", "开会 见面 上班"),
      ("请 请你 帮我 麻烦你", "发 发个 订 查 看看 看一下 给 带 带上"),
      ("吃 喝 做", "什么"),
      ("晚上 中午 早上 今天 你", "吃 吃饭"),
      ("确认 需要 见面 方便 可以 到家 有空", "吗 了吗"),
    ] {
      let words = right.split(separator: " ").map(String.init)
      for key in left.split(separator: " ") { map[String(key), default: []].formUnion(words) }
    }
    return map
  }()

  // Tie breakers for ambiguous initials, especially single digit function words.
  private static let common: [String: Int] = {
    var result = [String: Int]()
    for (score, words) in [
      (4, "我 你 我们 今天 明天 现在 一起 在 去 是 有 吗 了 的 不 要 想 和 到 就 把 给"),
      (
        3,
        "上午 下午 晚上 早上 公司 会议 开会 吃饭 回家 朋友 下班 上班 时候 什么时候 几点 一下 方便 发 见 好 可以 吧 请 麻烦 帮我 他 她 需要 这个 怎么 什么 没有 谢谢"
      ),
      (
        2,
        "周末 有空 地铁站 门口 机场 等你 等我 已经 马上 正在 晚点 在路上 会议室 一起去 九点 三点 五点 七点 十点 半小时 联系 回复 消息 电话 文件 电影 公园 见面 出发 到了 想去 想吃 上海 北京 出差 老师 同事 准备 吃 喝 出来 下雨 到家 开始 结束 怎么样 地址 打电话 打算 还是 回 说 看 再 也 还 会 能 都 他 先 哪 记得"
      ),
    ] {
      for word in words.split(separator: " ") {
        result[String(word)] = max(result[String(word)] ?? 0, score)
      }
    }
    return result
  }()

  func compactCost(_ word: Word, atStart: Bool, rank: Int) -> Int {
    let single = word.text.count == 1
    let full = word.spelling == primaryReading[word.text]
    var cost = 12 + min(3, rank / 4) - (Self.common[word.text] ?? 0)
    if full {
      cost -= min(word.spelling.count, 8)
      if single { cost += word.tag == "who" && atStart ? 4 : 7 }
    }
    if single && !full { cost += 2 }
    // A partial expansion may bridge neighboring words (gl + ma vs g + lma).
    // Prefer complete syllables or exact initials at otherwise similar scores.
    if !full && word.spelling.count > word.text.count && syllables[word.text] != nil { cost += 4 }
    if atStart {
      if ["who", "day", "now", "ask", "condition", "thanks"].contains(word.tag) { cost -= 5 }
      if ["我", "你", "我们", "请", "麻烦你"].contains(word.text) { cost -= 3 }
    }
    return cost
  }

  // Resolve the two preceding words once for each surviving path. Every
  // possible next word can then reuse a small noncapturing scoring function.
  typealias PhraseBonus = @Sendable (Word) -> Int

  private static let completedEvents: Set<String> = [
    "开完会", "散会", "下班", "下课", "放学", "上完课", "忙完", "到家", "到公司",
    "吃完饭", "吃完早饭", "吃完午饭", "吃完晚饭",
  ]

  private static func contactAction(_ word: Word) -> Int {
    switch word.text {
    case "回电话", "回消息", "打电话", "发消息", "发邮件": return 14
    default: return 0
    }
  }

  func phraseBonus(after prior: Word, before: Word?) -> PhraseBonus? {
    // Keep the time boundary alive before a short 再 / 给 is swallowed by
    // a longer word such as 之后. These rules only rescore matching paths.
    if Self.completedEvents.contains(prior.text), before?.tag == "who" {
      let spelled = before?.text == "我" && before?.spelling == "wo"
      return { word in
        if word.text == "再" { return spelled ? 24 : 12 }
        if word.text == "后" { return 3 }
        return 0
      }
    }
    if prior.text == "再", let before,
      Self.completedEvents.contains(before.text)
        || ["后", "之后", "以后"].contains(before.text) || before.tag == "place" || before.tag == "city"
    {
      return { word in
        if word.tag == "send" || (word.text == "给" && before.tag != "place" && before.tag != "city")
        {
          return 13
        }
        return before.tag == "place" && ["go", "arrive", "work"].contains(word.tag) ? 12 : 0
      }
    }
    if before?.tag == "who" && ["不会", "不能"].contains(prior.text) {
      return { $0.text == "给" ? 12 : 0 }
    }
    if prior.text == "给" && ["再", "不会", "不能"].contains(before?.text ?? "") {
      return { $0.tag == "who" ? 9 : 0 }
    }
    if before?.text == "给", prior.tag == "who" { return { Self.contactAction($0) } }
    if prior.tag == "send" && ["联系", "回复"].contains(prior.text) && before?.text == "再" {
      return { $0.tag == "who" ? 10 : 0 }
    }
    if before?.text == "到" && ["place", "city"].contains(prior.tag) {
      return { $0.text == "再" ? 8 : ($0.text == "门口" ? 10 : 0) }
    }
    switch prior.text {
    case "在", "到", "去", "先去", "想去":
      if prior.text == "先去" { return { $0.tag == "place" ? 8 : 0 } }
      if before?.text == "要" && prior.text == "去" {
        return { $0.tag == "place" && ["医院", "机场", "学校"].contains($0.text) ? 12 : 0 }
      }
      if prior.text == "在" && prior.spelling == "zai" && before?.tag == "who" {
        return { $0.tag == "place" ? 9 : 0 }
      }
      if before?.tag == "day" && prior.text == "在" { return { $0.tag == "place" ? 4 : 0 } }
      if before?.tag == "together" { return { $0.tag == "travel" ? 8 : 0 } }
      if before?.text == "后" { return { $0.tag == "where" ? 20 : 0 } }
    case "可以", "能":
      if before?.tag == "clock" || before?.tag == "when" {
        return { ["到", "出发", "到家"].contains($0.text) ? 8 : 0 }
      }
      if before?.text == "后" { return { $0.text == "给" ? 10 : 0 } }
    case "发个", "发一份":
      if before?.tag == "ask" { return { $0.tag == "object" ? 6 : 0 } }
    case "发给" where before?.tag == "object": return { $0.tag == "who" ? 9 : 0 }
    case "什么", "有什么": return { ["计划", "安排", "问题", "办法"].contains($0.text) ? 12 : 0 }
    case "帮我", "帮忙": return { ["问", "问一下", "处理一下"].contains($0.text) ? 13 : 0 }
    case "方便": return { ["接", "接听", "说话", "打电话"].contains($0.text) ? 10 : 0 }
    case "接", "接听": return { $0.text == "电话" ? 14 : 0 }
    case "一起", "一起去":
      if before?.text == "早上" && prior.tag == "go" {
        return { $0.text == "公司" ? 9 : Self.activityBonus($0) }
      }
      return { Self.activityBonus($0) }
    case "我们": return { $0.text == "等会" ? 6 : 0 }
    case "等会", "等会儿": return { $0.tag == "together" ? 8 : 0 }
    case "先" where before?.tag == "ask": return { $0.tag == "ask" ? 19 : 0 }
    case "我", "你":
      if prior.spelling == primaryReading[prior.text] {
        return { $0.tag == "day" && ["昨天", "前天"].contains($0.text) ? 6 : 0 }
      }
    case "今天", "明天":
      if before?.text == "我" { return { $0.text == "要" ? 3 : 0 } }
    case "门口", "楼下":
      if before?.tag == "place" { return { $0.tag == "wait" ? 8 : 0 } }
    case "晚点", "稍后":
      if before?.tag == "meal" { return { $0.tag == "send" ? 11 : 0 } }
    case "后" where before?.tag == "work": return { ["可以", "能", "想去"].contains($0.text) ? 11 : 0 }
    default: break
    }
    switch (before?.tag, prior.tag) {
    case ("at", "place"): return { $0.tag == "near" && $0.text == "门口" ? 10 : 0 }
    case ("go", "place"): return { $0.tag == "again" && $0.text == "再" ? 3 : 0 }
    case ("doing", "meal"): return { $0.tag == "soon" ? 10 : 0 }
    case ("period", "go") where before?.text == "早上": return { $0.text == "公司" ? 9 : 0 }
    case ("who", "work"): return { $0.text == "后" ? 3 : 0 }
    case ("ask", "prep") where prior.text == "把": return { $0.tag == "object" ? 8 : 0 }
    case ("prep", "object") where before?.text == "把": return { $0.tag == "send" ? 6 : 0 }
    case ("who", "period"):
      return { $0.tag == "where" ? 9 : ($0.tag == "clock" ? 8 : 0) }
    default: return nil
    }
  }

  private static func activityBonus(_ word: Word) -> Int {
    if ["爬山", "散步"].contains(word.text) { return 8 }
    return word.text == "看" ? 7 : 0
  }

  func compactBonus(from prior: Word, to word: Word, before: Word?) -> Int {
    guard !prior.text.isEmpty else { return 0 }
    if prior.text == word.text { return -10 }
    // 晚点 is indexed as both a time of day and a relative delay.
    if before?.tag == "work" && word.text == "可以" && ["晚点", "稍后"].contains(prior.text) {
      return -5
    }
    // A time or place often bridges a subject and an action. Check the
    // bridge before the pair rules below, especially for ambiguous 在 / 到.
    switch (before?.tag, prior.tag, word.tag) {
    case (_, "who", "at") where before?.text == word.text: return -14
    case ("who", "want", "who") where prior.text == "想": return -4
    case ("ask", _, _) where prior.text == "问" && word.text == "一下": return 12
    case ("day", "period", _) where ["在", "一起", "一起去"].contains(word.text): return 8
    case ("at", "place", "wait"): return 12
    case ("already", "at", "place") where prior.text == "到": return 12
    case ("who", "already", "at") where before?.text == "我": return 15
    case ("who", "doing", _)
    where before?.text == "我" && word.spelling == primaryReading[word.text]: return 12
    case ("who", "day", "need") where before?.text == "我" && prior.text == "今天": return 10
    case ("day", "need", "at") where word.text == "在": return 0
    case (_, "place", _) where before?.text == "到" && word.text == "了": return 11
    default: break
    }
    // Resolve ambiguous initials by the role the word plays in the clause.
    switch prior.tag {
    case "who":
      if prior.text == "我" && word.tag == "day" && word.spelling == primaryReading[word.text]
        && ["今天", "昨天", "前天"].contains(word.text) && prior.spelling == primaryReading[prior.text]
      {
        return 11
      }
      if before?.text.isEmpty == true, ["你", "你们", "您"].contains(prior.text),
        ["上午", "下午", "早上", "晚上"].contains(word.text)
      {
        return 3
      }
      if prior.text == "我们" && word.tag == "doing" { return 7 }
      if before?.tag == "send" && word.tag == "state" { return -5 }
      if prior.text == "我们" && word.tag == "work" { return 5 }
      if prior.text == "我们" && word.tag == "period" { return 6 }
    case "day":
      if word.text == "打算" { return 7 }
      if word.text == "先" { return 6 }
      if word.tag == "who" && prior.text == "周末" { return -3 }
      if word.tag == "who" && before?.tag == "who" { return -8 }
      if word.tag == "period" && word.text.count > 1
        && ["今天", "明天", "后天", "昨天"].contains(prior.text)
      {
        return 7
      }
    case "ask":
      if word.text == "问" { return 14 }
      if word.tag == "ask" { return word.text == "帮我" ? 8 : 6 }
      if word.tag == "who" && before?.tag == "ask" { return -4 }
      if word.text == "为" { return -6 }
      if word.text == "能否" { return -5 }
    case "soon":
      if word.tag == "send" && word.text.count >= 3 { return 12 }
    case "place" where ["等你", "等我"].contains(word.text): return 9
    case "period" where word.text == "回家": return prior.text == "晚上" ? 11 : 7
    case "period" where word.tag == "need": return 9
    case "go" where prior.text == "去" && word.text == "公园": return 8
    case "at" where prior.text == "在" && ["地铁站", "家"].contains(word.text): return 9
    case "already" where prior.text == "已经" && ["到", "到了", "到家", "到公司"].contains(word.text):
      return 10
    case "clock" where prior.text == "几点" && ["有空", "方便"].contains(word.text): return 13
    case "clock" where word.text == "再见": return 0
    case "can" where word.text == "帮我": return 10
    case "work" where word.text == "后": return 8
    case "work" where word.tag == "soon": return 6
    case "doing" where word.tag == "do": return 10
    case "do" where word.tag == "what": return 10
    case "clock" where word.text == "见面": return 10
    case "period" where word.text.hasPrefix("在哪"): return 11
    case "where" where word.text == "见面": return 10
    case "at" where word.tag == "city": return 9
    case "place" where word.tag == "near" && before?.tag == "at": return 8
    case "can" where word.text == "到" && before?.tag == "when": return 8
    case "go" where word.text == "医院": return 7
    case "send" where word.tag == "object" && prior.text == "发个": return 8
    case "now" where word.tag == "where": return 14
    case "object" where word.text == "给": return 9
    default: break
    }
    if ["上午", "下午"].contains(prior.text) && word.text == "去" { return 8 }
    if before?.tag == "period" && prior.tag == "clock" && word.tag == "meet" { return 8 }
    if prior.text == "后" && word.tag == "together" { return 8 }
    if prior.text == "博物馆" && word.text == "看展" { return 12 }
    // Prefer the longer known continuation over an unrelated same-code word.
    if let before, before.tag == "who",
      continuations[before.text + prior.text]?.contains(word.text) == true
    {
      return 9
    }
    if prior.tag == "place" && ["看展", "散步", "旅游"].contains(word.text) { return 9 }
    if prior.tag == "city" && ["出差", "旅行", "旅游"].contains(word.text) { return 9 }
    if prior.tag == "soon" && word.tag == "send" { return 6 }
    if prior.text == "我" && word.text == "在路上" { return 10 }
    if prior.tag == "period" && word.tag == "clock" {
      // A short clock may share digits with a very different hour.
      // Keep unusual combinations selectable, and leave full spellings alone.
      if word.spelling == initials[word.text] {
        let hour = word.text.first
        if prior.text == "下午", let hour, "七八九十".contains(hour) { return -3 }
        if ["早上", "上午"].contains(prior.text), let hour, "一两三".contains(hour) { return -3 }
        if prior.text == "晚上", let hour, "一两三四五".contains(hour) { return -3 }
      }
      return 5
    }
    if prior.tag == "period" && word.text == "就" { return -6 }
    if prior.tag == "clock" && word.tag == "place" { return 7 }
    if prior.tag == "place" && word.tag == "travel" { return 7 }
    if prior.tag == "who" && (word.tag == "who" || word.tag == "end") { return -7 }
    if prior.tag == "city" && word.tag == "end" { return -3 }
    if prior.tag == "place" && word.text == "吧" && before?.tag == "go" { return -2 }
    if prior.tag == "place" && word.tag == "work" && ["公园", "博物馆", "电影院"].contains(prior.text) {
      return -7
    }
    if prior.tag == "who" && word.spelling.count >= 4 && word.spelling == primaryReading[word.text]
      && prior.spelling == primaryReading[prior.text]
    {
      return word.tag == "want" ? 10 : 6
    }
    if Self.collocations[prior.text]?.contains(word.text) == true { return 6 }
    if ["end", "link"].contains(prior.tag) && ["了", "吧", "吗", "呢"].contains(prior.text)
      && word.tag != "end"
    {
      return -5
    }
    if continuations[prior.text]?.contains(word.text) == true { return 3 }
    if prior.tag == word.tag && !["object", "verb"].contains(word.tag) { return -6 }
    if links[prior.tag]?.contains(word.tag) != true { return -4 }
    return 0
  }

  func compactEnding(_ word: Word) -> Int {
    switch word.tag {
    case "end", "meet", "arrive", "work", "meal": return 3
    case "prep", "at", "from", "want", "doing", "adverb", "quantity": return -6
    default: return 0
    }
  }
}

/// Keep alternatives in full-pinyin coordinates after expanding the draft.
struct CompactExpansion {
  let input: String
  let explicit: Bool
  let caret: Int
  let lead: SentencePart?
  let leads: [SentencePart]
  let edits: CompactEdits
  let alternatives: [Int: [Conversation.Word]]
  let candidates: Set<String>
  let focus: Set<Int>
  let wordPreferences: [String: TypingHabits.WordPreference]
}

extension Conversation {
  func compactAlternatives(for part: SentencePart, mask: String, paths: [SentencePath]) -> [Word] {
    let code = KeypadIndex.code(mask)
    let entries =
      mask.contains(where: \.isNumber)
      ? (digits[code] ?? []).filter { NineKey.matches($0.spelling, mask: mask) }
      : readings[mask] ?? []
    var seen = Set([part.text])
    var result = [Word]()
    func offer(_ text: String) {
      guard seen.insert(text).inserted, let spelling = primaryReading[text] else { return }
      result.append(Word(text: text, spelling: spelling, tag: classes[text] ?? ""))
    }
    // A competing sentence with matching boundaries is a better local
    // replacement than a random word that happens to share the digits.
    for path in paths {
      if let other = path.parts.first(where: { $0.id == part.id && $0.spelling.count == mask.count }
      ) {
        offer(other.text)
      }
    }
    // Keep same-topic choices in the first screenful, even for crowded digits.
    for word in entries where word.tag == classes[part.text] { offer(word.text) }
    for word in entries { offer(word.text) }
    return result.filter { isRelatedChoice(part.text, $0.text) }
      + result.filter { !isRelatedChoice(part.text, $0.text) }
  }
}

/// Bounded search shared by compact sentence grammars. Every word must
/// consume actual keys and respect all letter and word locks.
final class CompactMatcher {
  private let input, code: String
  private let model: Conversation
  private let pinned: [Int: Conversation.Word]

  init(_ input: String, in model: Conversation, pinned: [Int: Conversation.Word]) {
    self.input = input
    self.code = KeypadIndex.code(input)
    self.model = model
    self.pinned = pinned
  }

  private(set) var matches = [SentencePath]()
  private var parts = [SentencePart]()
  private var seen = Set<String>()
  private var budget = 160

  func offer(_ offset: Int) {
    guard offset == input.utf8.count, matches.count < 4 else { return }
    let path = SentencePath(parts: parts)
    if seen.insert(path.text).inserted { matches.append(path) }
  }

  func walk(_ words: ArraySlice<String>, from offset: Int, then next: (Int) -> Void) {
    guard let word = words.first else {
      next(offset)
      return
    }
    guard budget > 0, offset < input.utf8.count, matches.count < 4 else { return }
    for form in [model.initials[word], model.primaryReading[word]].compactMap({ $0 }) {
      guard budget > 0 else { return }
      let end = offset + form.utf8.count
      guard end <= input.utf8.count,
        code.dropFirst(offset).hasPrefix(KeypadIndex.code(form)),
        NineKey.matches(form, mask: String(input.dropFirst(offset).prefix(form.count))),
        !pinned.contains(where: { start, fixed in
          start < end && offset < start + fixed.spelling.count
            && (start != offset || fixed.text != word || fixed.spelling != form)
        })
      else { continue }
      budget -= 1
      parts.append(SentencePart(id: offset, spelling: form, text: word))
      walk(words.dropFirst(), from: end, then: next)
      parts.removeLast()
    }
  }

  func word(_ word: String, _ offset: Int, _ next: (Int) -> Void) {
    walk([word], from: offset, then: next)
  }
}
