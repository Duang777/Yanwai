import Foundation

/// Keep a delay relative to an appointment distinct from a countdown to arrival.
/// Only a complete first-person statement can bypass the local numeral filter.
enum ArrivalPlan {
  private static let durations = [
    ("十分钟", "ten minutes"), ("五分钟", "five minutes"), ("十五分钟", "fifteen minutes"),
    ("二十分钟", "twenty minutes"), ("三十分钟", "thirty minutes"), ("四十分钟", "forty minutes"),
    ("四十五分钟", "forty-five minutes"), ("五十分钟", "fifty minutes"),
    ("一分钟", "one minute"), ("两分钟", "two minutes"), ("三分钟", "three minutes"),
    ("半小时", "half an hour"), ("半个小时", "half an hour"), ("一刻钟", "fifteen minutes"),
  ]
  private static let durationNames = Set(durations.map(\.0))
  private static let modals = ["可能会", "可能要", "可能", "会"]
  private static let delays = ["晚到", "迟到"]
  private static let journeys = [
    ["还", "在路上"], ["已经", "在路上了"], ["已经", "在路上"], ["在路上了"], ["在路上"],
  ]

  static func isDurationChange(_ left: String, _ right: String) -> Bool {
    durationNames.contains(left) && durationNames.contains(right)
  }

  private struct Statement {
    let subject: String
    let journey: String?
    let rest: String

    init?(_ text: Substring) {
      guard text.count <= 32, text.first == "我" else { return nil }
      subject = text.hasPrefix("我们") ? "我们" : "我"
      var body = text.dropFirst(subject.count)
      journey = journeys.first(where: { body.hasPrefix($0.joined()) })?.joined()
      if let journey {
        body = body.dropFirst(journey.count)
        if body.first == "，" || body.first == "," {
          body = body.dropFirst().drop(while: { $0 == " " })
        }
      }
      rest = String(body)
    }

    var lead: String {
      guard let journey else { return "" }
      let qualifier = journey.hasPrefix("还") ? "still " : journey.hasPrefix("已经") ? "already " : ""
      return subject == "我"
        ? "I’m " + qualifier + "on my way. " : "We’re " + qualifier + "on our way. "
    }

    var person: String { subject == "我" ? "I" : "We" }
  }

  private static func current(_ context: String) -> Substring {
    let start = context.lastIndex { "。！？!?\n".contains($0) }.map { context.index(after: $0) }
    return context[(start ?? context.startIndex)...]
  }

  // Generic duration completions such as 就到 contradict a declared delay.
  static func endsInDelay(_ context: String) -> Bool {
    guard context.hasSuffix("分钟") || context.hasSuffix("小时") || context.hasSuffix("刻钟") else {
      return false
    }
    let text = String(current(context))
    return lesson(.init(text, from: .zh, to: .en)) != nil
  }

  static func continuation(_ context: String) -> Conversation.Situation? {
    guard !context.isEmpty, let input = Statement(current(context)) else { return nil }
    if input.journey != nil && input.rest.isEmpty { return .onTheWay }
    if modals.contains(where: { modal in delays.contains { input.rest == modal + $0 } }) {
      return .delayLength
    }
    return nil
  }

  static func lesson(_ request: LearningRequest) -> EnglishPattern? {
    guard request.source == .zh, request.target == .en else { return nil }
    var text = request.text[...]
    if let last = text.last, "。！.!".contains(last) { text = text.dropLast() }
    guard let input = Statement(text) else { return nil }
    if input.rest.isEmpty {
      // Keep the existing curated 我在路上了 card.
      guard input.journey != nil, text.last != "，", text.last != ",", text != "我在路上了" else {
        return nil
      }
      let focus = input.subject == "我" ? "on my way" : "on our way"
      return EnglishPattern(
        sentence: String(input.lead.dropLast()), focus: focus, meaning: "在路上",
        tip: "on my way 表示已经动身，不代表快到了。")
    }
    var body = input.rest[...]
    let today = body.hasPrefix("今天")
    if today { body = body.dropFirst(2) }
    let modal = modals.first(where: body.hasPrefix)
    if let modal { body = body.dropFirst(modal.count) }
    let uncertain = modal?.hasPrefix("可能") == true
    let auxiliary = uncertain ? " might" : "’ll"
    let prefix = input.lead + input.person + auxiliary
    let end = today ? " today." : "."
    let delayTip = uncertain ? "might 保留「可能」。时长放在 late 前，表示比约定时间晚多久。" : "时长放在 late 前，表示比约定时间晚多久。"
    if modal != nil && (delays.contains(String(body)) || body == "稍微晚一点到" || body == "晚一点到") {
      let slight = body.hasSuffix("一点到")
      let focus = (uncertain ? "might be " : "be ") + (slight ? "a little late" : "late")
      return EnglishPattern(
        sentence: prefix + (slight ? " be a little late" : " be late") + end,
        focus: focus, meaning: (uncertain ? "可能" : "") + (slight ? "晚一点到" : "迟到"),
        tip: "预计晚到可以用 be late，不要说成已经迟到。")
    }
    for (zh, en) in durations {
      if (modal != nil || input.journey != nil)
        && (delays.contains { body == $0 + zh } || body == "晚" + zh + "到")
      {
        let focus = en + " late"
        return EnglishPattern(
          sentence: prefix + " be " + focus + end, focus: focus,
          meaning: "晚到" + zh, tip: delayTip)
      }
      if body == zh + "后到" || body == zh + "后就到" || body == zh + "就到" || body == zh + "到"
        || body == "还有" + zh + "就到"
      {
        let focus = "in " + en
        return EnglishPattern(
          sentence: prefix + " be there " + focus + end, focus: focus,
          meaning: zh + "后", tip: "in 加时长表示再过多久到，没有说会迟到。")
      }
    }
    return nil
  }

  static func candidates(
    _ input: String, after context: String, in model: Conversation,
    pinned: [Int: Conversation.Word]
  ) -> [SentencePath] {
    guard (3...96).contains(input.utf8.count) else { return [] }
    let previous = continuation(context)
    guard previous != nil || input.first == "w" || input.first == "9" else { return [] }
    let matcher = CompactMatcher(input, in: model, pinned: pinned)
    let word = matcher.word
    let offer = matcher.offer
    func duration(_ offset: Int, _ next: (Int) -> Void) {
      for (zh, _) in durations { word(zh, offset, next) }
    }
    func delay(_ action: Int, modal: Bool) {
      for verb in delays {
        word(verb, action) { time in
          if modal { offer(time) }
          duration(time, offer)
        }
      }
      word("晚", action) { time in
        duration(time) { word("到", $0, offer) }
      }
      if modal {
        matcher.walk(["稍微", "晚一点", "到"], from: action, then: offer)
        matcher.walk(["晚一点", "到"], from: action, then: offer)
      }
    }
    func estimate(_ offset: Int, travelling: Bool) {
      guard offset < input.utf8.count else { return }
      func withModal(_ start: Int) {
        for modal in modals {
          word(modal, start) { delay($0, modal: true) }
        }
      }
      withModal(offset)
      word("今天", offset, withModal)
      if travelling { delay(offset, modal: false) }
      duration(offset) { end in
        word("到", end, offer)
        for connector in ["后", "就"] {
          word(connector, end) { word("到", $0, offer) }
        }
        matcher.walk(["后", "就", "到"], from: end, then: offer)
      }
    }
    if previous == .onTheWay { estimate(0, travelling: true) }
    if previous == .delayLength { duration(0, offer) }
    for subject in ["我", "我们"] {
      word(subject, 0) { first in
        for journey in journeys {
          matcher.walk(journey[...], from: first) { end in
            offer(end)
            estimate(end, travelling: true)
          }
        }
        estimate(first, travelling: false)
      }
    }
    return matcher.matches
  }
}
