import Foundation

/// Tile identity controls reuse, while the displayed text determines correctness.
struct SentencePuzzle {
  struct Tile: Identifiable, Equatable {
    let id: Int
    let text: String
    var key: String { WrittenAnswer.comparable(text) }
  }

  let tiles: [Tile]
  private let expected: [String]
  private(set) var placed = [Tile]()
  private(set) var firstMismatch: Int?
  var complete: Bool { placed.count == tiles.count }
  var remaining: [Tile] { tiles.filter { !placed.contains($0) } }

  init?(_ lesson: Lesson, target: Language) {
    guard lesson.personal?.kind != .word else { return nil }
    let sentence = FocusText(lesson.text(target), language: target)
    let tokens = sentence.tokens
    guard tokens.count > 1 else { return nil }
    let focus = lesson.span(in: target)
    // Keep the study phrase intact unless it spans the entire sentence.
    let keep = focus.start > tokens[0].span.start || focus.end < tokens[tokens.count - 1].span.end
    var chunks: [String] = []
    var i = 0
    let step = (tokens.count + 11) / 12
    while i < tokens.count {
      let first = i
      if keep && tokens[i].span.start == focus.start {
        while i < tokens.count && tokens[i].span.end <= focus.end { i += 1 }
      }
      if i == first {
        i += 1
        while i < tokens.count && i - first < step && (!keep || tokens[i].span.start != focus.start)
        {
          i += 1
        }
      }
      guard let chunk = sentence.span(from: first, through: i - 1) else { return nil }
      chunks.append(chunk.text)
    }
    let ordered = chunks.enumerated().map { Tile(id: $0.offset, text: $0.element) }
    let keys = ordered.map(\.key)
    guard Set(keys).count > 1 else { return nil }
    expected = keys
    var mixed = ordered.shuffled()
    if mixed.map(\.key) == keys { mixed.append(mixed.removeFirst()) }
    tiles = mixed
  }

  mutating func place(_ tile: Tile) {
    guard remaining.contains(tile) else { return }
    placed.append(tile)
    firstMismatch = nil
  }

  mutating func remove(_ tile: Tile) {
    placed.removeAll { $0.id == tile.id }
    firstMismatch = nil
  }

  mutating func reset(keepPrefix: Bool = false) {
    placed = Array(placed.prefix(keepPrefix ? firstMismatch ?? 0 : 0))
    firstMismatch = nil
  }

  mutating func check() -> Bool? {
    guard complete else { return nil }
    firstMismatch = expected.indices.first { placed[$0].key != expected[$0] }
    return firstMismatch == nil
  }
}
