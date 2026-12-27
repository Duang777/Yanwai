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
