import Foundation

/// Only promote a live candidate. A saved identifier alone cannot insert text.
/// These identifiers are compact lookup keys, not a privacy or encryption boundary.
struct TypingHabits {
  static let key = "nineKeyHabits.v1"
  private static let limit = 256
  private struct Pick: Codable {
    let code, choice: UInt64
    var count: Int
  }
  private var picks = [Pick]()
  var count: Int { picks.count }

  init(defaults: UserDefaults) {
    guard let data = defaults.data(forKey: Self.key), data.count <= 32768,
      let stored = try? JSONDecoder().decode([Pick].self, from: data),
      stored.count <= Self.limit
    else { return }
    picks = stored.filter { (1...6).contains($0.count) }
  }

  private static func id(_ value: String) -> UInt64 {
    value.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
  }

  private static func code(_ raw: String, compact: Bool) -> UInt64 {
    id((compact ? "i" : "p") + raw)
  }

  // A lead preference transfers only between paths with the same numeric
  // prefix, the same segmentation and the same second word. Never create a
  // phrase or override a different continuation just because its keys collide.
  private static func leadKey(_ path: SentencePath) -> UInt64? {
    guard path.parts.count >= 3 else { return nil }
    let first = path.parts[0]
    let next = path.parts[1]
    return id("lead/" + KeypadIndex.code(first.spelling) + "/" + next.text)
  }

  struct WordPreference: Equatable {
    fileprivate let key: UInt64
    fileprivate let choice: UInt64

    static func word(_ index: Int, in path: SentencePath) -> Self? {
      guard index > 0, path.parts.indices.contains(index) else { return nil }
      let part = path.parts[index]
      guard let group = Conversation.habitGroup(part.text) else { return nil }
      let context = path.parts[index - 1].text
      let code = KeypadIndex.code(part.spelling)
      return Self(
        key: TypingHabits.id("word1/\(group)/\(context)/\(code)"),
        choice: TypingHabits.id(part.text))
    }

    // Transfer only an isolated replacement, not a different segmentation
    // or a guess about which of several changes the user meant.
    static func correction(from original: SentencePath, to selected: SentencePath) -> Self? {
      guard original.parts.count == selected.parts.count else { return nil }
      let differences = original.parts.indices.filter { original.parts[$0] != selected.parts[$0] }
      guard differences.count == 1, let index = differences.first,
        let prior = word(index, in: original), let replacement = word(index, in: selected),
        prior.key == replacement.key, prior.choice != replacement.choice
      else { return nil }
      return replacement
    }
  }

  private func localMatch(in paths: [SentencePath]) -> Candidate? {
    guard let top = paths.first else { return nil }
    for path in paths.dropFirst() {
      guard let word = WordPreference.correction(from: top, to: path),
        picks.contains(where: { $0.code == word.key && $0.choice == word.choice && $0.count >= 2 })
      else { continue }
      return Candidate(text: path.text, consumed: path.consumed)
    }
    return nil
  }

  func preferred(_ raw: String, compact: Bool, among choices: [Candidate], paths: [SentencePath])
    -> Candidate?
  {
    guard !picks.isEmpty else { return nil }
    let code = Self.code(raw, compact: compact)
    if let exact = picks.first(where: { $0.code == code }) {
      guard exact.count >= 2 else { return nil }
      return choices.first { $0.consumed == raw.count && Self.id($0.text) == exact.choice }
    }
    guard compact, let first = paths.first else { return nil }
    if let key = Self.leadKey(first),
      let hint = picks.first(where: { $0.code == key && $0.count >= 2 }),
      let match = paths.first(where: {
        Self.leadKey($0) == key && Self.id($0.parts[0].text) == hint.choice
      })
    {
      return choices.first { $0.text == match.text }
    }
    guard let candidate = localMatch(in: paths), choices.contains(candidate) else {
      return nil
    }
    return candidate
  }

  private mutating func increment(_ code: UInt64, choice id: UInt64) {
    var strength = 1
    if let old = picks.firstIndex(where: { $0.code == code }) {
      let previous = picks.remove(at: old)
      if previous.choice == id { strength = min(6, previous.count + 1) }
    }
    picks.insert(Pick(code: code, choice: id, count: strength), at: 0)
    if picks.count > Self.limit { picks.removeLast() }
  }

  mutating func record(
    _ raw: String, compact: Bool, choice: String, filteredPath: SentencePath?,
    word: WordPreference? = nil, defaults: UserDefaults
  ) {
    increment(Self.code(raw, compact: compact), choice: Self.id(choice))
    if compact, let word { increment(word.key, choice: word.choice) }
    if compact, let filteredPath, let key = Self.leadKey(filteredPath) {
      increment(key, choice: Self.id(filteredPath.parts[0].text))
    }
    save(defaults)
  }

  mutating func forget(
    _ raw: String, compact: Bool, path: SentencePath?, word: WordPreference? = nil,
    defaults: UserDefaults
  ) {
    let code = Self.code(raw, compact: compact)
    let lead = compact ? path.flatMap(Self.leadKey) : nil
    picks.removeAll { $0.code == code || $0.code == lead || $0.code == word?.key }
    save(defaults)
  }

  mutating func clear(_ defaults: UserDefaults) {
    picks.removeAll()
    defaults.removeObject(forKey: Self.key)
  }

  func save(_ defaults: UserDefaults) {
    if picks.isEmpty {
      defaults.removeObject(forKey: Self.key)
    } else if let data = try? JSONEncoder().encode(picks) {
      defaults.set(data, forKey: Self.key)
    }
  }
}
