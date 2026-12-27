import Foundation

/// A revision-scoped alternative. The replacement can have different word
/// boundaries, but covers the very same interval of the original keys.
struct CompactChange: Equatable, Identifiable {
  let original: String
  let replacement: [SentencePart]
  let target: String
  var text: String { replacement.map(\.text).joined() }
  var id: String { target }

  static func options(_ paths: [SentencePath]) -> [CompactChange] {
    guard let first = paths.first else { return [] }
    return paths.dropFirst().compactMap { path in
      guard first.consumed == path.consumed else { return nil }
      let start = zip(first.parts, path.parts).prefix { $0 == $1 }.count
      // The left rail already handles the beginning. Require a shared anchor
      // and never suggest swapping an entire sentence as a local edit.
      guard start > 0 else { return nil }
      let suffix = zip(first.parts.reversed(), path.parts.reversed()).prefix { $0 == $1 }.count
      let old = first.parts.dropFirst(start).dropLast(suffix)
      let new = path.parts.dropFirst(start).dropLast(suffix)
      guard !old.isEmpty, !new.isEmpty, old.first?.id == new.first?.id,
        min(old.count, new.count) == 1, max(old.count, new.count) <= 2
      else { return nil }
      let change = Self(
        original: old.map(\.text).joined(), replacement: Array(new), target: path.text)
      guard change.original != change.text, change.text.count <= 3, change.original.count <= 3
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
      ("dining", "吃早饭 吃晚饭 吃午饭 吃完饭"),
      ("period", "下午 下雨 上午 早上 晚上 中午"),
      ("activity", "散步 跑步 旅行 露营"),
      ("recipient", "他 她 它"),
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
    if classes[current] == "clock" { return classes[other] == "clock" }
    guard let group = Self.exchangeGroups[current] else { return false }
    return group == Self.exchangeGroups[other]
  }

  func diversifyCompact(_ paths: [SentencePath], mask: String, pinned: [Int: Word])
    -> [SentencePath]
  {
    guard let top = paths.first else { return paths }
    let numeric = mask.contains(where: \.isNumber)
    var output = paths
    var offered = Set([top.text])
    var inserted = 0
    for (index, part) in top.parts.enumerated() where index > 0 && pinned[part.id] == nil {
      let group = Self.exchangeGroups[part.text]
      let clock = classes[part.text] == "clock"
      guard group != nil || clock else { continue }
      let input = String(mask.dropFirst(part.id).prefix(part.spelling.count))
      guard !numeric || input.contains(where: \.isNumber) else { continue }
      let matches = numeric ? digits[KeypadIndex.code(part.spelling)] ?? [] : readings[input] ?? []
      let related = matches.filter { word in
        let sameTopic = clock ? word.tag == "clock" : Self.exchangeGroups[word.text] == group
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
        if inserted == 2 { return output }
        break
      }
    }
    return output
  }
}
