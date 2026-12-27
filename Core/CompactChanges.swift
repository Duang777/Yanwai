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
  private var groups = [[SentencePart]]()
  private var previews = [SentencePath]()
  var preview: SentencePath? { previews.last }
  var isEmpty: Bool { groups.isEmpty }

  mutating func apply(_ change: CompactChange, path: SentencePath) {
    groups.append(change.replacement)
    previews.append(path)
  }

  mutating func undo() {
    if !groups.isEmpty { groups.removeLast() }
    _ = previews.popLast()
  }

  func pins(in model: Conversation) -> [Int: Conversation.Word] {
    var result = [Int: Conversation.Word]()
    for group in groups {
      for part in group {
        result[part.id] = .init(
          text: part.text, spelling: part.spelling, tag: model.classes[part.text] ?? "")
      }
    }
    return result
  }

  mutating func changeLead(length: Int) {
    previews.removeAll()
    groups.removeAll { ($0.first?.id ?? 0) < length }
  }

  mutating func edit(_ range: Range<Int>?, delta: Int) {
    previews.removeAll()
    guard let range else {
      groups = []
      return
    }
    groups = groups.compactMap { group in
      guard let first = group.first, let last = group.last else { return nil }
      if last.id + last.spelling.count <= range.lowerBound { return group }
      guard first.id >= range.upperBound else { return nil }
      return group.map { SentencePart(id: $0.id + delta, spelling: $0.spelling, text: $0.text) }
    }
  }
}

extension Conversation {
  /// Keep plausible same-code substitutions reachable even when several
  /// unrelated parses crowd them out of the beam. Never change the winner.
  private static let exchangeGroups: [String: Int] = {
    let groups = [
      "邮件 文件 资料 附件 照片 链接 文档",
      "开会 见面 集合 碰面",
      "回家 回来 过来 回去 到家",
      "早饭 晚饭 午饭 早餐 午餐 晚餐",
      "吃早饭 吃晚饭 吃午饭 吃完饭",
      "下午 下雨 上午 早上 晚上 中午",
      "散步 跑步 旅行 露营",
    ]
    var membership = [String: Int]()
    for (index, group) in groups.enumerated() {
      for text in group.split(separator: " ") { membership[String(text)] = index }
    }
    return membership
  }()

  func diversifyCompact(_ paths: [SentencePath], mask: String, pinned: [Int: Word])
    -> [SentencePath]
  {
    guard let top = paths.first, mask.contains(where: \.isNumber) else { return paths }
    var output = paths
    var offered = Set([top.text])
    var inserted = 0
    for (index, part) in top.parts.enumerated() where index > 0 && pinned[part.id] == nil {
      let group = Self.exchangeGroups[part.text]
      let clock = classes[part.text] == "clock"
      guard group != nil || clock else { continue }
      let input = String(mask.dropFirst(part.id).prefix(part.spelling.count))
      guard input.contains(where: \.isNumber) else { continue }
      let matches = digits[KeypadIndex.code(part.spelling)] ?? []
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
