import Foundation

struct EnglishPattern {
  let sentence: String
  let focus: String
  let meaning: String
  let tip: String?

  /// Whole-sentence rules shared by all hosts, without a tokenizer or SQLite.
  static func match(_ request: LearningRequest) -> Self? {
    FollowUp.match(request) ?? EverydaySentence.arrangement(request)
  }
}

/// Offline English for a follow-up action. Every character must belong to
/// the speaker, time clause, polarity or action. No substring translation.
enum FollowUp {
  // Neutral dictionary forms only. No inferred recipient, polarity or tense.
  static let expressions = [
    "回电话": "call back", "打电话": "make a call", "回消息": "text back",
    "发消息": "send a message", "开完会": "finish a meeting",
    "发邮件": "send an email", "回邮件": "reply to an email", "发信息": "send a message",
    "回个电话": "call back", "打个电话": "make a call", "发个消息": "send a message",
  ]
  static let longestExpression = expressions.keys.map(\.count).max() ?? 2

  private enum Person: String, CaseIterable {
    case we = "我们"
    case they = "他们"
    case theyFemale = "她们"
    case youAll = "你们"
    case i = "我"
    case you = "你"
    case polite = "您"
    case he = "他"
    case she = "她"

    var subject: String {
      switch self {
      case .we: "we"
      case .they, .theyFemale: "they"
      case .you, .polite, .youAll: "you"
      case .i: "I"
      case .he: "he"
      case .she: "she"
      }
    }
    var object: String {
      switch self {
      case .we: "us"
      case .they, .theyFemale: "them"
      case .you, .polite, .youAll: "you"
      case .i: "me"
      case .he: "him"
      case .she: "her"
      }
    }
  }

  private static let events = [
    "开完会": "after the meeting", "散会": "after the meeting", "下班": "after work",
    "下课": "after class", "上完课": "after class", "放学": "after school",
    "吃完午饭": "after lunch", "吃完晚饭": "after dinner", "吃完早饭": "after breakfast",
    "看完电影": "after the movie", "考试结束": "after the exam",
  ]
  private static let relative = [
    "到家": "home", "到公司": "to the office", "到酒店": "to the hotel", "到机场": "to the airport",
  ]

  private static let eventNames =
    (Array(events.keys) + Array(relative.keys)
    + ["吃完饭", "忙完", "晚点", "稍后"]).sorted { $0.count > $1.count }

  // Only propose a first-person continuation for an entire, positive
  // clause. A quoted plan or a negated event should not make a promise.
  static func canContinue(_ clause: String) -> Bool {
    var rest = clause[...]
    if rest.hasPrefix("等") { rest = rest.dropFirst() }
    guard rest.hasPrefix("我") else { return false }
    rest = rest.dropFirst()
    if rest.hasSuffix("以后") || rest.hasSuffix("之后") {
      rest = rest.dropLast(2)
    } else if rest.hasSuffix("后") && rest != "稍后" {
      rest = rest.dropLast()
    }
    return eventNames.contains(String(rest))
  }

  // Contrast actions with the same recipient, so remembering the pronoun
  // alone cannot solve the question.
  static func alternatives(for answer: String) -> [RecallQuiz.Option]? {
    for person in Person.allCases {
      let recipient = person.object
      let phrases = [
        ("call " + recipient + " back", "回电话"),
        ("text " + recipient + " back", "回消息"),
        ("email " + recipient, "发邮件"),
        ("let " + recipient + " know", "通知对方"),
      ]
      guard phrases.contains(where: { $0.0 == answer.lowercased() }) else { continue }
      return phrases.filter { $0.0 != answer.lowercased() }.map { text, meaning in
        let capital = answer.first?.isUppercase == true
        return .init(
          text: capital ? text.prefix(1).uppercased() + text.dropFirst() : text, meaning: meaning)
      }
    }
    return nil
  }

  private static func time(_ event: String, speaker: Person) -> String? {
    if let phrase = events[event] { return phrase }
    let subject = speaker.subject
    let singular = speaker == .he || speaker == .she
    if let place = relative[event] {
      return "when " + subject + (singular ? " gets " : " get ") + place
    }
    let be = subject == "I" ? "I’m" : subject + (singular ? "’s" : "’re")
    switch event {
    case "吃完饭": return "when " + be + " done eating"
    case "忙完": return "when " + be + " done"
    case "晚点", "稍后": return "later"
    default: return nil
    }
  }

  private struct Action {
    let verb, meaning: String
    let tip: String?
    init(_ verb: String, _ meaning: String, tip: String? = nil) {
      self.verb = verb
      self.meaning = meaning
      self.tip = tip
    }
  }

  private static func action(_ text: String, speaker: Person) -> Action? {
    for person in Person.allCases where person.subject != speaker.subject {
      let zh = person.rawValue
      let object = person.object
      switch text {
      case "给" + zh + "回电话", "回" + zh + "电话":
        return Action(
          "call " + object + " back", "给" + zh + "回电话",
          tip: "把代词 " + object + " 放在 call 和 back 之间。")
      case "给" + zh + "打电话": return Action("give " + object + " a call", "给" + zh + "打个电话")
      case "回" + zh + "消息", "给" + zh + "回消息":
        return Action("text " + object + " back", "给" + zh + "回消息", tip: "加上 back 表示回复对方。")
      case "给" + zh + "发消息", "给" + zh + "发信息":
        return Action("send " + object + " a message", "给" + zh + "发消息")
      case "给" + zh + "发邮件": return Action("email " + object, "给" + zh + "发邮件")
      case "联系" + zh: return Action("get in touch with " + object, "跟" + zh + "联系")
      case "回复" + zh, "答复" + zh: return Action("get back to " + object, "稍后答复" + zh)
      case "告诉" + zh, "通知" + zh: return Action("let " + object + " know", "告诉" + zh)
      default: continue
      }
    }
    return nil
  }

  /// Replace only the final action, retaining the actual speaker, recipient,
  /// polarity, timing and punctuation. The caller verifies each new parse.
  static func substitutions(_ original: String) -> [String] {
    let punctuation = original.last.flatMap { "。.!！".contains($0) ? String($0) : nil } ?? ""
    let body = original.dropLast(punctuation.count)
    for person in Person.allCases {
      let recipient = person.rawValue
      let alternatives = [
        "给" + recipient + "回电话", "给" + recipient + "回消息",
        "给" + recipient + "发邮件", "通知" + recipient,
      ]
      let endings =
        alternatives + [
          "给" + recipient + "打电话", "给" + recipient + "发信息", "回" + recipient + "电话",
          "回" + recipient + "消息", "联系" + recipient, "回复" + recipient,
          "答复" + recipient, "告诉" + recipient,
        ]
      guard let action = endings.first(where: body.hasSuffix) else { continue }
      let prefix = body.dropLast(action.count)
      return alternatives.filter { $0 != action }.map { String(prefix) + $0 + punctuation }
    }
    return []
  }

  static func match(_ request: LearningRequest) -> EnglishPattern? {
    guard request.source == .zh, request.target == .en, request.text.count <= 40 else { return nil }
    var rest = request.text[...]
    if let last = rest.last, "。.!！".contains(last) { rest = rest.dropLast() }
    func eat(_ key: String) -> Bool {
      guard rest.hasPrefix(key) else { return false }
      rest = rest.dropFirst(key.count)
      return true
    }
    func person() -> Person? { Person.allCases.first { eat($0.rawValue) } }
    let wait = eat("等")
    let initial = person()
    // Consume a complete event, never a matching suffix of a longer clause.
    let when = eventNames.first(where: eat)
    if let when {
      if when != "晚点" && when != "稍后" {
        _ = eat("以后") || eat("之后") || eat("后")
      }
      _ = eat("，") || eat(",")
    } else if wait {
      return nil
    }
    guard let speaker = initial ?? person() else { return nil }
    let secondPerson = speaker.subject == "you"
    let lead: String
    if secondPerson {
      // The common second-person request is an imperative, not a promise.
      guard when != nil, !wait else { return nil }
      if eat("别") || eat("不要") {
        lead = "Don’t "
      } else {
        guard eat("再") else { return nil }
        lead = ""
      }
    } else {
      let subject = speaker.subject.capitalized
      if eat("不会") {
        lead = subject + " won’t "
      } else if eat("不能") {
        lead = subject + " can’t "
      } else if eat("不想") {
        lead = subject + (speaker == .he || speaker == .she ? " doesn’t" : " don’t") + " want to "
      } else if eat("不") {
        lead = subject + " won’t "
      } else {
        let future = eat("会")
        guard future || when != nil else { return nil }
        if when != nil { _ = eat("再") }
        lead = subject + "’ll "
      }
    }
    guard let action = action(String(rest), speaker: speaker) else { return nil }
    let verb = action.verb
    let focus = lead.isEmpty ? verb.prefix(1).uppercased() + verb.dropFirst() : verb
    let tail = when.flatMap { time($0, speaker: speaker) }.map { " " + $0 } ?? ""
    return EnglishPattern(
      sentence: lead + focus + tail + ".", focus: focus, meaning: action.meaning, tip: action.tip)
  }
}
