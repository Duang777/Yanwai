import Foundation

/// Only the last complete selection made by this keyboard. No surrounding
/// text is imported from the host or saved to disk.
struct CommitReview {
  enum Origin {
    case candidate
    case continuation(previousPairs: PredictionMemory?)
  }

  var origin: Origin = .candidate
  var isContinuation: Bool {
    if case .continuation = origin { return true }
    return false
  }

  var revision: Int
  let hostLength: Int
  let expires = ContinuousClock.now.advanced(by: .seconds(30))
  let previous, inserted, raw: String
  let caret: Int
  let compact: Bool
  let alternatives: [Candidate]
  let spellings: [Candidate: String]
  let wordPreferences: [String: TypingHabits.WordPreference]
  let previousHabits: TypingHabits?
  let previousMemory: CandidateMemory?
  // Keep punctuation out of the candidates, their lookup keys and learned choices.
  private(set) var questionMark = ""
  var committed: String { inserted + questionMark }
  var expected: String { previous + committed }
  var expectedLength: Int { hostLength + committed.utf16.count }
  var original: String { committed.trimmingCharacters(in: .whitespaces) }

  func appendingQuestionMark(_ mark: String, at now: ContinuousClock.Instant = .now) -> Self? {
    guard mark == "？" || mark == "?", !isContinuation, questionMark.isEmpty,
      now < expires, expected.count < 80
    else { return nil }
    var copy = self
    copy.questionMark = mark
    return copy
  }

  func display(_ choice: Candidate) -> String { choice.text + questionMark }

  func englishFocus(for choice: Candidate) -> String? {
    guard let edit = edit(replacingWith: choice),
      let input = LearningRequest(edit.keep + edit.append, from: .zh, to: .en).activeLocalSentence()
    else { return nil }
    return EnglishPattern.match(input)?.focus
  }

  static func eligible(_ text: String) -> Bool {
    (1...24).contains(text.count) && text.unicodeScalars.count == text.count
      && text.allSatisfy(MixedInput.isHan)
  }

  /// Shared edges highlight the smallest part of a suggestion that changed.
  static func difference(from old: String, to new: String) -> (prefix: Int, suffix: Int) {
    let left = zip(old, new).prefix { $0 == $1 }.count
    let right = zip(old.dropFirst(left).reversed(), new.dropFirst(left).reversed()).prefix {
      $0 == $1
    }.count
    return (left, right)
  }

  static func distance(from old: String, to new: String) -> Int {
    let edges = difference(from: old, to: new)
    return max(old.count, new.count) - edges.prefix - edges.suffix
  }

  /// Preserve the longest common prefix, including automatic spacing. Most
  /// same-code corrections then require only one backspace.
  func edit(replacingWith choice: Candidate?) -> SuffixEdit? {
    guard let choice else { return SuffixEdit(keep: previous, remove: committed, append: "") }
    guard alternatives.contains(choice) else { return nil }
    let next = (inserted.hasPrefix(" ") ? " " : "") + display(choice)
    let common = zip(committed, next).prefix { $0 == $1 }.count
    return SuffixEdit(
      keep: previous + committed.prefix(common), remove: String(committed.dropFirst(common)),
      append: String(next.dropFirst(common)))
  }
}

struct SuffixEdit: Equatable {
  let keep, remove, append: String
  enum Result { case applied, stale, interrupted }

  /// Each destructive step must still refer to the same field and suffix.
  /// Never continue through stale or unobservable host edits.
  @MainActor func apply(matches: (String) -> Bool, delete: () -> Void, insert: (String) -> Void)
    -> Result
  {
    var remaining = keep + remove
    guard matches(remaining) else { return .stale }
    for _ in remove {
      delete()
      remaining.removeLast()
      guard matches(remaining) else { return .interrupted }
    }
    if !append.isEmpty {
      insert(append)
      guard matches(keep + append) else { return .interrupted }
    }
    return .applied
  }
}
