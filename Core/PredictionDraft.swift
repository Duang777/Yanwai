import Foundation

/// All steps are previews. Replaying against the current suggestions prevents stale UI
/// or a changed personal phrase from producing an unexpected insertion.
struct PredictionDraft {
  struct Option: Identifiable, Equatable {
    let words: [String]
    let text: String
    var id: String { text }
  }

  static let limit = 8
  let revision: Int
  let original: String
  private let model: Conversation
  private let personal: [String]
  private let separate: Bool
  private let memory: PredictionMemory?
  private(set) var steps: [Option] = []

  init(
    revision: Int, original: String, model: Conversation, personal: [String], separate: Bool,
    memory: PredictionMemory? = nil
  ) {
    self.memory = memory
    self.revision = revision
    self.original = original
    self.model = model
    self.personal = personal
    self.separate = separate
  }

  var suffix: String { steps.map(\.text).joined() }
  private var context: String { original + suffix }
  private var used: Int { steps.reduce(0) { $0 + $1.words.count } }

  private func addition(_ word: String, after prefix: String) -> String {
    let english =
      prefix.last.map(MixedInput.latin) == true && word.first.map(MixedInput.latin) == true
    let space = english || separate && MixedInput.separated(prefix.last, word.first)
    return (space ? " " : "") + word
  }

  var options: [Option] {
    guard used < Self.limit else { return [] }
    let prefix = context
    var short = [Option]()
    var long = [Option]()
    let standard = model.next(prefix, personal: [], memory: memory)
    for word in model.next(prefix, personal: personal, memory: memory) {
      let first = addition(word, after: prefix)
      short.append(Option(words: [word], text: first))
      guard used + 2 <= Self.limit, first.count <= 12 else { continue }
      let after = prefix + first
      // Extend only curated links. Never generate speculative continuations of private snippets.
      guard standard.contains(word) else { continue }
      if let next = model.next(after, personal: [], memory: memory).first {
        let pair = first + addition(next, after: after)
        if pair.count <= 28 {
          long.append(Option(words: [word, next], text: pair))
        }
      }
    }
    var seen = Set<String>()
    return (short + long).filter {
      seen.insert($0.text).inserted && ($0.text + suffix).count <= 100
    }
  }

  mutating func append(_ option: Option) {
    guard options.contains(option) else { return }
    steps.append(option)
  }

  mutating func undo() {
    if !steps.isEmpty { steps.removeLast() }
  }
}
