import Foundation

/// Only the last complete selection made by this keyboard. No surrounding
/// text is imported from the host or saved to disk.
struct CommitReview {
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
  var expected: String { previous + inserted }
  var original: String { inserted.trimmingCharacters(in: .whitespaces) }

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
    guard let choice else { return SuffixEdit(keep: previous, remove: inserted, append: "") }
    guard alternatives.contains(choice) else { return nil }
    let next = (inserted.hasPrefix(" ") ? " " : "") + choice.text
    let common = zip(inserted, next).prefix { $0 == $1 }.count
    return SuffixEdit(
      keep: previous + inserted.prefix(common), remove: String(inserted.dropFirst(common)),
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
