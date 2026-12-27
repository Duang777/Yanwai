import Foundation

extension Conversation {
  // Stable identifiers outside Context.tsv's row range. Append new options
  // at the end of a row so existing on-device selections keep their meaning.
  enum Situation: Int, CaseIterable {
    case meeting = 1_000_000
    case invitation = 1_000_001
    case freeTime = 1_000_002
    case departure = 1_000_003
    case waiting = 1_000_004
    case gathering = 1_000_005
    case delayed = 1_000_006
    case attachment = 1_000_007
    case afterWork = 1_000_008
    case request = 1_000_009
    case call = 1_000_010
    case outdoors = 1_000_011
    case followUp = 1_000_012
    case fairWeather = 1_000_013
    case poorWeather = 1_000_014
    case onTheWay = 1_000_015
    case delayLength = 1_000_016

    var options: [String] {
      switch self {
      case .meeting: ["在公司见面", "几点见面", "在会议室开会", "一起去", "在哪里集合"]
      case .invitation: ["一起吃饭吧", "一起看电影", "几点见面", "一起去散步"]
      case .freeTime: ["有空吗", "方便吗", "几点下班", "什么时候有空"]
      case .departure: ["可以出发", "到公司", "方便", "下班", "回来"]
      case .waiting: ["等你", "等你过来", "等你一起走", "等你一会儿"]
      case .gathering: ["见面", "集合", "等你", "碰面吧"]
      case .delayed: ["晚点联系你", "稍后回复你", "晚点给你打电话"]
      case .attachment: ["发给我", "发到群里", "转发给我", "发给他"]
      case .afterWork: ["一起吃饭吧", "一起回家", "一起去散步", "再联系"]
      case .request: ["看一下吗", "查一下吗", "发个文件吗", "确认一下吗"]
      case .call: ["接电话吗", "说话吗", "过来吗"]
      case .followUp: ["再给你回电话", "再给你回消息", "再联系你", "再给你发邮件"]
      case .fairWeather: ["我们就一起去公园散步", "我们就一起去爬山", "我们就去跑步", "我们就去骑车"]
      case .poorWeather: ["我们就不去爬山了", "我们就不去了", "我们就去看电影", "我们就改天吧"]
      case .onTheWay: ["可能会晚到十分钟", "可能会晚到五分钟", "可能会晚到十五分钟", "可能会晚到二十分钟", "十分钟后到", "五分钟后到"]
      case .delayLength: ["十分钟", "五分钟", "十五分钟", "二十分钟", "半小时"]
      case .outdoors: ["一起去公园", "一起去爬山", "一起看电影", "一起吃饭吧"]
      }
    }
  }

  // Match the entire active sentence before splitting at a comma.
  func sentenceSituation(_ text: String) -> Situation? {
    ArrivalPlan.continuation(text) ?? WeatherPlan.continuation(text)
  }

  // Only parse the tail of the last clause. Consume whole words, so a stray
  // subject elsewhere in the sentence cannot select the wrong continuation.
  func situation(in clause: String) -> Situation? {
    if let scene = sentenceSituation(clause) { return scene }
    guard clause.count >= 3, clause.last.map(MixedInput.isHan) == true else { return nil }
    var rest = String(clause.suffix(24))
    func take(_ choices: [String]) -> String? {
      guard let match = choices.first(where: { rest.hasSuffix($0) }) else { return nil }
      rest.removeLast(match.count)
      return match
    }
    if FollowUp.canContinue(clause) { return .followUp }
    let end = previousWord(rest)
    if classes[end] == "object"
      && ["文件", "邮件", "地址", "资料", "照片", "链接", "定位", "附件", "文档"].contains(end)
    {
      return rest.dropLast(end.count).hasSuffix("把") ? .attachment : nil
    }
    if rest.hasSuffix("可以帮我") || rest.hasSuffix("能帮我") { return .request }
    if rest.hasSuffix("我们下班后") || rest.hasSuffix("我们下班以后") { return .afterWork }
    if rest.hasSuffix("我们周末") || rest.hasSuffix("我们这个周末") { return .outdoors }
    if ["吃饭", "上班", "工作", "上课", "开车", "开会"].contains(end) {
      let prefix = rest.dropLast(end.count)
      if prefix.hasSuffix("我正在") || prefix.hasSuffix("我在") { return .delayed }
    }
    if ["门口", "楼下", "出口", "出站口"].contains(end) {
      rest.removeLast(end.count)
      let place = previousWord(rest)
      guard classes[place] == "place" else { return nil }
      rest.removeLast(place.count)
      guard take(["在", "到"]) != nil else { return nil }
      if rest.hasSuffix("我们") { return .gathering }
      if rest.hasSuffix("我") { return .waiting }
      return nil
    }
    let question = take(["什么时候", "几点", "方便"])
    let period = take(["上午", "下午", "早上", "晚上", "中午", "傍晚"])
    let day = take(["今天", "明天", "后天", "周末", "现在", "下周一", "下周二", "下周三", "下周四", "下周五"])
    if rest.hasSuffix("你") {
      if let question { return question == "方便" ? .call : .departure }
      if period != nil { return .freeTime }
    }
    guard rest.hasSuffix("我们"), question == nil, let period else { return nil }
    if ["晚上", "中午", "傍晚"].contains(period) { return .invitation }
    if day == "周末" { return .outdoors }
    return .meeting
  }

  // Match an unfinished suffix against reviewed vocabulary only. For each
  // word the user may type its initials or full pinyin, including a prefix
  // of the last word. Memoize failed offsets to bound ambiguous segmentations.
  func matchesContinuation(_ phrase: String, input: String) -> Bool {
    let numeric = input.first?.isNumber == true
    guard (2...(numeric ? 12 : 24)).contains(input.count), (2...10).contains(phrase.count),
      phrase.allSatisfy(MixedInput.isHan)
    else { return false }
    var failed = Set<Int>()
    func match(_ start: Int, _ offset: Int) -> Bool {
      let state = start * (input.count + 1) + offset
      guard start < phrase.count, failed.insert(state).inserted else { return false }
      let suffix = input.dropFirst(offset)
      let tail = phrase.dropFirst(start)
      for length in (1...min(6, tail.count)).reversed() {
        let word = String(tail.prefix(length))
        guard let full = primaryReading[word] else { continue }
        var forms = [initials[word], full].compactMap { $0 }
        if !numeric { forms += letterBlends(for: word) }
        for form in forms {
          let code = numeric ? KeypadIndex.code(form) : form
          if code.hasPrefix(suffix) { return true }
          if suffix.hasPrefix(code) && match(start + length, offset + code.count) { return true }
        }
      }
      return false
    }
    return match(0, 0)
  }
}
