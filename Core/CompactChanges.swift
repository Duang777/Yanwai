import Foundation

/// A revision-scoped alternative. The replacement can have different word
/// boundaries, but covers the very same interval of the original keys.
struct CompactChange: Equatable, Identifiable {
  let original: String
  let replacement: [SentencePart]
  let target: String
  var text: String { replacement.map(\.text).joined() }
  var id: String { target }

  static func options(_ paths: [SentencePath], includeOpening: Bool = false) -> [CompactChange] {
    guard let first = paths.first else { return [] }
    return paths.dropFirst().compactMap { path in
      guard first.consumed == path.consumed else { return nil }
      let start = zip(first.parts, path.parts).prefix { $0 == $1 }.count
      let suffix = zip(first.parts.reversed(), path.parts.reversed()).prefix { $0 == $1 }.count
      // The numeric layout has its own opening rail. On QWERTY, a single
      // homophone at the start can be corrected if the entire tail agrees.
      guard
        start > 0
          || (includeOpening && suffix > 0 && suffix + 1 == first.parts.count
            && first.parts.count == path.parts.count
            && first.parts[0].spelling == path.parts[0].spelling)
      else { return nil }
      let old = first.parts.dropFirst(start).dropLast(suffix)
      let new = path.parts.dropFirst(start).dropLast(suffix)
      guard !old.isEmpty, !new.isEmpty, old.first?.id == new.first?.id,
        min(old.count, new.count) == 1, max(old.count, new.count) <= 2
      else { return nil }
      let change = Self(
        original: old.map(\.text).joined(), replacement: Array(new), target: path.text)
      let limit = ArrivalPlan.isDurationChange(change.original, change.text) ? 5 : 3
      guard change.original != change.text, change.text.count <= limit,
        change.original.count <= limit
      else { return nil }
      return change
    }
  }
}

struct CompactEdits {
  // A multi-word choice is removed as one unit on undo or an overlapping edit.
  private struct Group {
    let original: String
    var parts: [SentencePart]
    var preview: SentencePath?
  }
  private var groups = [Group]()
  var preview: SentencePath? { groups.last?.preview }
  var isEmpty: Bool { groups.isEmpty }

  var lastWord: SentencePart? {
    guard let last = groups.last, last.parts.count == 1,
      let group = Conversation.habitGroup(last.original),
      Conversation.habitGroup(last.parts[0].text) == group
    else { return nil }
    return last.parts[0]
  }

  mutating func apply(_ change: CompactChange, path: SentencePath) {
    groups.append(Group(original: change.original, parts: change.replacement, preview: path))
  }

  mutating func undo() { _ = groups.popLast() }

  func pins(in model: Conversation) -> [Int: Conversation.Word] {
    var result = [Int: Conversation.Word]()
    for group in groups {
      for part in group.parts {
        result[part.id] = .init(
          text: part.text, spelling: part.spelling, tag: model.classes[part.text] ?? "")
      }
    }
    return result
  }

  mutating func changeLead(length: Int) {
    edit(0..<length, delta: 0)
  }

  mutating func edit(_ range: Range<Int>?, delta: Int) {
    guard let range else {
      groups.removeAll()
      return
    }
    groups = groups.compactMap { group in
      guard let first = group.parts.first, let last = group.parts.last else { return nil }
      var retained = group
      retained.preview = nil
      if last.id + last.spelling.count <= range.lowerBound { return retained }
      guard first.id >= range.upperBound else { return nil }
      if delta != 0 {
        retained.parts = group.parts.map {
          SentencePart(id: $0.id + delta, spelling: $0.spelling, text: $0.text)
        }
      }
      return retained
    }
  }
}

extension Conversation {
  /// Keep plausible same-code substitutions reachable even when several
  /// unrelated parses crowd them out of the beam. Never change the winner.
  private static let exchangeGroups: [String: String] = {
    // Stable names are part of the on-device preference identifier.
    let groups = [
      ("document", "邮件 文件 资料 附件 照片 链接 文档"),
      ("meeting", "开会 见面 集合 碰面"),
      ("direction", "回家 回来 过来 回去 到家"),
      ("meal", "早饭 晚饭 午饭 早餐 午餐 晚餐"),
      ("finishedMeal", "吃完早饭 吃完午饭 吃完晚饭"),
      ("dining", "吃早饭 吃晚饭 吃午饭 吃完饭"),
      ("period", "下午 下雨 上午 早上 晚上 中午"),
      ("activity", "散步 跑步 旅行 露营"),
      ("recipient", "他 她 它"),
      ("thirdPlural", "他们 她们"),
      ("forwardTo", "发给他 发给她"),
      ("contact", "联系他 联系她"),
      ("intent", "先 想 要"),
      ("destination", "广州 杭州 北京 上海 南京 西安 成都 深圳"),
      ("landmark", "学校 医院"),
      ("departure", "出发 吃饭"),
    ]
    var membership = [String: String]()
    for (key, group) in groups {
      for text in group.split(separator: " ") { membership[String(text)] = key }
    }
    return membership
  }()

  /// A new set of alternatives never opts into cross-sentence learning implicitly.
  static func habitGroup(_ text: String) -> String? {
    guard let group = exchangeGroups[text],
      ["document", "meeting", "meal", "dining", "activity"].contains(group)
    else { return nil }
    return group
  }

  func isRelatedChoice(_ current: String, _ other: String) -> Bool {
    if (current == "下雨" && other == "下雪") || (current == "下雪" && other == "下雨") { return true }
    if classes[current] == "duration" { return ArrivalPlan.isDurationChange(current, other) }
    if classes[current] == "clock" { return classes[other] == "clock" }
    guard let group = Self.exchangeGroups[current] else { return false }
    return group == Self.exchangeGroups[other]
  }

  // Keep the time slots independent. A digit sequence may encode both
  // "what time" and an actual hour, or either morning or evening.
  struct Appointment {
    let clock: Int
    let action: String
    let confirmation: Bool
    let period: String

    var likelyHour: String {
      if period == "下午" { return "两点" }
      return action == "起床" ? "六点" : "九点"
    }

    func otherClock(_ current: String) -> String {
      if current == "几点" { return likelyHour }
      if !confirmation { return "几点" }
      return current == "六点" ? (period == "下午" ? "两点" : "九点") : "六点"
    }

    var otherPeriod: String? {
      switch period {
      case "晚上": return "早上"
      case "早上": return "晚上"
      default: return nil
      }
    }
  }

  func appointment(_ path: SentencePath) -> Appointment? {
    let parts = path.parts
    guard let subject = parts.first, ["你", "您", "你们"].contains(subject.text),
      let i = parts.firstIndex(where: { classes[$0.text] == "clock" }),
      (2...3).contains(i), parts.count > i + 1,
      parts[1..<i].allSatisfy({ ["day", "period"].contains(classes[$0.text] ?? "") })
    else { return nil }
    let confirmation = parts.last?.text == "吗"
    let action = parts[(i + 1)...].dropLast(confirmation ? 1 : 0).map(\.text).joined()
    guard EverydaySentence.timeQuestions[action] != nil else { return nil }
    return Appointment(
      clock: i, action: action, confirmation: confirmation, period: parts[i - 1].text)
  }

  private func timeReplacement(_ part: SentencePart, with text: String, mask: String)
    -> SentencePart?
  {
    let input = String(mask.dropFirst(part.id).prefix(part.spelling.count))
    guard part.text != text else { return nil }
    for form in [initials[text], primaryReading[text]].compactMap({ $0 }) {
      if KeypadIndex.code(input) == KeypadIndex.code(form), NineKey.matches(form, mask: input) {
        return SentencePart(id: part.id, spelling: form, text: text)
      }
    }
    return nil
  }

  func timeQuestion(_ paths: [SentencePath], mask: String) -> [SentencePath] {
    guard var first = paths.first else { return paths }
    let numeric = mask.contains(where: \.isNumber)
    // A fully spelled pronoun can be split into several one-key fragments.
    // Only prefer it if the complete remainder has identical word boundaries.
    if numeric,
      let whole = paths.dropFirst().first(where: { path in
        guard let lead = path.parts.first, lead.text == "您",
          lead.spelling == primaryReading[lead.text],
          path.parts.count < first.parts.count, appointment(path) != nil
        else { return false }
        return first.parts.suffix(path.parts.count - 1).elementsEqual(path.parts.dropFirst())
      })
    {
      first = whole
    }
    guard let slot = appointment(first) else { return paths }
    let i = slot.clock
    func replace(_ position: Int, with text: String) {
      if let replacement = timeReplacement(first.parts[position], with: text, mask: mask) {
        first.parts[position] = replacement
      }
    }
    if first.parts[i].spelling.count == 2 && (numeric || !slot.confirmation) {
      let fixed = numeric && (slot.confirmation || (slot.action == "见面" && slot.period == "下午"))
      replace(i, with: fixed ? slot.likelyHour : "几点")
    }
    if slot.period == "早上" && ["回家", "回来", "到家", "下班"].contains(slot.action) {
      replace(i - 1, with: "晚上")
    } else if slot.period == "晚上" && ["起床", "上班"].contains(slot.action) {
      replace(i - 1, with: "早上")
    }
    guard first.parts != paths[0].parts else { return paths }
    return [first] + paths.filter { $0.text != first.text }.prefix(7)
  }

  func diversifyCompact(_ paths: [SentencePath], mask: String, pinned: [Int: Word])
    -> [SentencePath]
  {
    guard let top = paths.first else { return paths }
    let numeric = mask.contains(where: \.isNumber)
    var output = paths
    var offered = Set([top.text])
    var inserted = 0
    let time = numeric ? appointment(top) : nil
    if let time {
      let i = time.clock
      var alternatives = [(i, time.otherClock(top.parts[i].text))]
      if let period = time.otherPeriod { alternatives.append((i - 1, period)) }
      for (position, text) in alternatives {
        let part = top.parts[position]
        guard pinned[part.id] == nil,
          let replacement = timeReplacement(part, with: text, mask: mask)
        else { continue }
        var next = top
        next.parts[position] = replacement
        output.removeAll { $0.text == next.text }
        inserted += 1
        output.insert(next, at: inserted)
      }
    }
    for (index, part) in top.parts.enumerated() where index > 0 && pinned[part.id] == nil {
      if let time, index == time.clock || index == time.clock - 1 { continue }
      if inserted == 2 { break }
      let weather =
        (part.text == "下雨" || part.text == "下雪")
        && classes[top.parts[0].text] == "condition"
      let group = Self.exchangeGroups[part.text]
      let clock = classes[part.text] == "clock"
      guard group != nil || clock || weather else { continue }
      let input = String(mask.dropFirst(part.id).prefix(part.spelling.count))
      guard !numeric || input.contains(where: \.isNumber) else { continue }
      let matches = numeric ? digits[KeypadIndex.code(part.spelling)] ?? [] : readings[input] ?? []
      let related = matches.filter { word in
        let sameTopic =
          weather
          ? (word.text == "下雨" || word.text == "下雪")
          : clock ? word.tag == "clock" : Self.exchangeGroups[word.text] == group
        return sameTopic && word.text != part.text && NineKey.matches(word.spelling, mask: input)
      }
      // Favor minimal changes such as 文件 → 邮件 over 文件 → 资料.
      let closest = related.sorted {
        CommitReview.distance(from: part.text, to: $0.text)
          < CommitReview.distance(from: part.text, to: $1.text)
      }
      for word in closest {
        var next = top
        next.parts[index] = SentencePart(id: part.id, spelling: word.spelling, text: word.text)
        guard offered.insert(next.text).inserted else { continue }
        let position = output.firstIndex { $0.text == next.text }
        if let position, position <= 2 { break }
        if let position { output.remove(at: position) }
        let near = CommitReview.distance(from: part.text, to: word.text) == 1
        output.insert(next, at: min(output.count, near ? 2 : 3))
        inserted += 1
        break
      }
    }
    // Keep short pronoun alternatives reachable after beam pruning without
    // moving other well-ranked choices or relaxing a typed letter.
    guard let lead = top.parts.first, pinned[0] == nil, top.parts.count > 1,
      let variants = Self.openingAlternatives[lead.text]
    else { return output }
    let input = String(mask.prefix(lead.spelling.count))
    let entries = numeric ? digits[KeypadIndex.code(input)] ?? [] : readings[input] ?? []
    for alternative in variants {
      guard
        let word = entries.first(where: {
          $0.text == alternative && $0.tag == "who" && NineKey.matches($0.spelling, mask: input)
        })
      else { continue }
      var next = top
      next.parts[0] = SentencePart(id: 0, spelling: word.spelling, text: word.text)
      guard next.text.count >= 4, !output.contains(where: { $0.text == next.text }) else {
        continue
      }
      output.append(next)
    }
    return output
  }

  private static let openingAlternatives: [String: [String]] = [
    "我": ["我们"], "我们": ["我"], "他": ["她"], "她": ["他"], "他们": ["她们"], "她们": ["他们"],
  ]
}
