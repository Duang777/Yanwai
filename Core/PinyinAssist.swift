import Foundation

struct PinyinSuggestions {
  enum Hint: Equatable {
    case shortcut
    case correction(String)
    case fuzzy(String)
    case sentence
    case personal
    case preferred
    case english, mixed, completion
    var title: String {
      switch self {
      case .shortcut: "简拼"
      case .correction(let key): "纠错 · " + key
      case .fuzzy(let key): "模糊 · " + key
      case .sentence: "整句"
      case .personal: "词库"
      case .preferred: "常选"
      case .english: "英文"
      case .mixed: "混输"
      case .completion: "补全"
      }
    }
    var needsConfirmation: Bool {
      switch self {
      case .correction, .fuzzy, .completion: true
      default: false
      }
    }
  }

  var choices = [Candidate]()
  var hints = [Candidate: Hint]()

  init() {}

  init(
    input: String, dictionary: Pinyin, shortcuts: Pinyin?, fuzzy: Bool, preferred: String?,
    decoded: String? = nil
  ) {
    let count = input.utf8.count
    guard (1...Pinyin.maxInput).contains(count), input.utf8.allSatisfy({ (97...122).contains($0) })
    else { return }
    let base = dictionary.candidates(input, decoded: decoded)
    // A correction and an abbreviated prefix may render the same word. Keep the higher-ranked match.
    var seen = Set<String>()
    func append(_ candidate: Candidate, _ hint: Hint? = nil) {
      guard seen.insert(candidate.text).inserted else { return }
      choices.append(candidate)
      if let hint { hints[candidate] = hint }
    }
    if let preferred,
      let match = base.first(where: { $0.consumed == count && $0.text == preferred })
    {
      append(match, .preferred)
    }
    let exact = dictionary.rowID(input) != nil
    for item in base.prefix(4) where item.consumed == count { append(item) }
    let short = shortcuts?.direct(input) ?? []
    for word in short.prefix(exact ? 2 : 5) {
      append(Candidate(text: word, consumed: count), .shortcut)
    }
    func offer(_ key: String, hint: Hint) {
      for word in dictionary.direct(key, limit: 2) {
        append(Candidate(text: word, consumed: count), hint)
      }
    }
    if !exact && count >= 3 && count <= 24 && short.isEmpty {
      var letters = Array(input.utf8)
      for i in (1..<count).reversed() where letters[i] != letters[i - 1] {
        letters.swapAt(i, i - 1)
        let key = String(decoding: letters, as: UTF8.self)
        letters.swapAt(i, i - 1)
        offer(key, hint: .correction(key))
        if hints.count >= 4 { break }
      }
    }
    if fuzzy, count <= 24 {
      for key in Self.variants(input) {
        offer(key, hint: .fuzzy(key))
        if hints.count >= 9 { break }
      }
    }
    // An unfinished second word must not make the first abbreviation disappear.
    // Use a single split and a bounded number of alternatives on the keystroke path.
    if let shortcuts, !exact, short.isEmpty, (3...24).contains(count),
      base.first?.consumed != count
    {
      var partial: Candidate?
      var joins = 0
      for split in (2..<count).reversed() {
        let left = String(input.prefix(split))
        let right = String(input.dropFirst(split))
        let leftShort = shortcuts.direct(left, limit: 1).first
        if partial == nil, let leftShort {
          partial = Candidate(text: leftShort, consumed: split)
        }
        let rightShort = shortcuts.direct(right, limit: 1).first
        guard leftShort != nil || rightShort != nil,
          let prefix = dictionary.direct(left, limit: 1).first ?? leftShort,
          let suffix = dictionary.direct(right, limit: 1).first ?? rightShort
        else { continue }
        append(Candidate(text: prefix + suffix, consumed: count), .shortcut)
        joins += 1
        if joins == 3 { break }
      }
      if let partial { append(partial, .shortcut) }
    }
    for item in base { append(item) }
    for word in short { append(Candidate(text: word, consumed: count), .shortcut) }
  }

  // Change one initial or one final, never combine substitutions recursively.
  private static func variants(_ input: String) -> [String] {
    var keys = [String]()
    for (a, b) in [("z", "zh"), ("c", "ch"), ("s", "sh"), ("l", "n")] {
      if input.hasPrefix(b) {
        keys.append(a + input.dropFirst(b.count))
      } else if input.hasPrefix(a) {
        keys.append(b + input.dropFirst(a.count))
      }
    }
    for ending in ["an", "en", "in"] {
      if input.hasSuffix(ending) { keys.append(input + "g") }
      if input.hasSuffix(ending + "g") { keys.append(String(input.dropLast())) }
    }
    return keys
  }
}

/// Only explicitly chosen homophones participate. Row and column numbers refer to this dictionary version.
struct CandidateMemory {
  private struct Pick: Codable {
    let row: Int
    let column: Int
    let repeated: Bool
  }
  private static let key = "pinyinColumns-v14"
  private let defaults: UserDefaults
  private var picks: [Pick]

  private static let legacyKey = "pinyinColumns-v10"

  init(
    defaults: UserDefaults,
    migration: URL? = Bundle.main.url(forResource: "PreferenceMap", withExtension: "tsv")
  ) {
    self.defaults = defaults
    func load(_ key: String) -> [Pick]? {
      guard let data = defaults.data(forKey: key),
        let loaded = try? JSONDecoder().decode([Pick].self, from: data), loaded.count <= 128
      else { return nil }
      return loaded
    }
    if let current = load(Self.key) {
      picks = current
    } else if let legacy = load(Self.legacyKey), let migration,
      let table = try? String(contentsOf: migration, encoding: .utf8)
    {
      // Only migrate unchanged candidate lists. A changed column could otherwise
      // silently promote a word that was never chosen.
      let ranges = table.split(separator: "\n").compactMap { line -> (Int, Int?)? in
        let pair = line.split(separator: "\t")
        guard pair.count == 2, let start = Int(pair[0]) else { return nil }
        return (start, Int(pair[1]))
      }
      picks = legacy.compactMap { pick in
        guard let delta = ranges.last(where: { $0.0 <= pick.row })?.1 else { return nil }
        let (row, overflow) = pick.row.addingReportingOverflow(delta)
        guard !overflow, row >= 0 else { return nil }
        return Pick(row: row, column: pick.column, repeated: pick.repeated)
      }
      if let data = try? JSONEncoder().encode(picks) {
        defaults.set(data, forKey: Self.key)
        defaults.removeObject(forKey: Self.legacyKey)
      }
    } else {
      picks = []
    }
  }

  var count: Int { picks.count }

  func preferred(for input: String, in dictionary: Pinyin) -> String? {
    guard let row = dictionary.rowID(input),
      let pick = picks.first(where: { $0.row == row && $0.repeated })
    else { return nil }
    let words = dictionary.direct(input, limit: 128)
    return words.indices.contains(pick.column) ? words[pick.column] : nil
  }

  mutating func record(_ candidate: Candidate, input: String, dictionary: Pinyin) {
    guard candidate.consumed == input.count, let row = dictionary.rowID(input) else { return }
    let words = dictionary.direct(input, limit: 128)
    guard words.count > 1, let column = words.firstIndex(of: candidate.text) else { return }
    let previous = picks.first { $0.row == row }
    if column == 0 && previous == nil { return }
    picks.removeAll { $0.row == row }
    if column != 0 {
      picks.insert(Pick(row: row, column: column, repeated: previous?.column == column), at: 0)
    }
    if picks.count > 128 { picks.removeLast() }
    persist()
  }

  func persist() {
    if picks.isEmpty {
      defaults.removeObject(forKey: Self.key)
    } else {
      defaults.set(try? JSONEncoder().encode(picks), forKey: Self.key)
    }
  }

  mutating func clear() {
    picks.removeAll()
    defaults.removeObject(forKey: Self.key)
    defaults.removeObject(forKey: Self.legacyKey)
  }
}
