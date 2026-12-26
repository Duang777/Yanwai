import Foundation

/// Rows are sorted ASCII keys followed by space-separated spellings. Only the line offsets
/// stay in the index, so the keyboard does not allocate a String for each English word.
struct KeypadIndex {
  static let shared: KeypadIndex = {
    guard let url = Bundle.main.url(forResource: "Keypad", withExtension: "tsv"),
      let data = try? Data(contentsOf: url, options: .mappedIfSafe)
    else { return KeypadIndex(data: Data()) }
    return KeypadIndex(data: data)
  }()
  static let groups = ["", "", "abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz"]
  private static let mapping = Array("22233344455566677778889999".utf8)
  private let bytes: [UInt8]
  private let offsets: [Int]

  init(data: Data) {
    let raw = Array(data)
    var starts = [0]
    for i in raw.indices where raw[i] == 10 { starts.append(i + 1) }
    if starts.last != raw.count { starts.append(raw.count) }
    offsets = starts
    bytes = raw
  }

  static func code(_ input: String) -> String {
    String(
      decoding: input.lowercased().utf8.map {
        (97...122).contains($0) ? mapping[Int($0 - 97)] : $0
      }, as: UTF8.self)
  }

  func forEachEnglishWord(_ body: (String) -> Void) {
    for (start, end) in zip(offsets, offsets.dropFirst()) where bytes[start] == 101 {
      let row = bytes[start..<end]
      guard let split = row.firstIndex(of: 9) else { continue }
      for term in row[(split + 1)...].prefix(while: { $0 != 10 }).split(separator: 32) {
        body(String(decoding: term, as: UTF8.self))
      }
    }
  }

  func words(_ key: String) -> [String] {
    let needle = Array((key + "\t").utf8)
    var low = 0
    var high = offsets.count - 1
    while low < high {
      let mid = (low + high) / 2
      let line = bytes[offsets[mid]..<offsets[mid + 1]]
      if line.starts(with: needle) {
        return line.dropFirst(needle.count).prefix { $0 != 10 }.split(separator: 32).map {
          String(decoding: $0, as: UTF8.self)
        }
      }
      if line.lexicographicallyPrecedes(needle) { low = mid + 1 } else { high = mid }
    }
    return []
  }
}

struct NineKey {
  let index: KeypadIndex
  let dictionary: Pinyin
  let shortcuts: Pinyin?

  struct Result {
    var suggestions = PinyinSuggestions()
    var readings = [String]()
    var spellings = [Candidate: String]()
    var bestReading = ""
  }

  // A letter retained from the full keyboard constrains that position to one spelling.
  static func matches(_ spelling: String, mask: String) -> Bool {
    spelling.utf8.count == mask.utf8.count
      && zip(spelling.utf8, mask.utf8).allSatisfy {
        $0 == $1 || (50...57).contains($1)
      }
  }

  func resolve(
    _ input: String, filter: String?, preferred: (String) -> String?, decoded: String? = nil
  ) -> Result {
    let mask = input.lowercased()
    let digits = KeypadIndex.code(mask)
    let count = digits.utf8.count
    guard (1...Pinyin.maxInput).contains(count), digits.utf8.allSatisfy({ (50...57).contains($0) })
    else { return Result() }
    var result = Result()
    var seen = Set<String>()
    func append(_ text: String, _ key: String, _ hint: PinyinSuggestions.Hint? = nil) {
      guard seen.insert(text).inserted else { return }
      let candidate = Candidate(text: text, consumed: key.count)
      result.suggestions.choices.append(candidate)
      result.spellings[candidate] = key
      if let hint { result.suggestions.hints[candidate] = hint }
    }
    var groups = [(String, [String], Bool)]()
    for n in (1...min(24, count)).reversed() {
      let prefix = String(digits.prefix(n))
      let constraint = String(mask.prefix(n))
      for key in index.words("p" + prefix) where Self.matches(key, mask: constraint) {
        var words = dictionary.direct(key, limit: 128)
        guard !words.isEmpty else { continue }
        result.readings.append(key)
        if let chosen = preferred(key), let position = words.firstIndex(of: chosen) {
          words.remove(at: position)
          words.insert(chosen, at: 0)
        }
        groups.append((key, words, false))
      }
      if let shortcuts, n == count {
        for key in index.words("s" + prefix) where Self.matches(key, mask: constraint) {
          let words = shortcuts.direct(key, limit: 3)
          if !words.isEmpty { groups.append((key, words, true)) }
        }
      }
    }
    if let filter, let group = groups.first(where: { $0.0 == filter && !$0.2 }) {
      for word in group.1 { append(word, filter) }
      result.bestReading = filter
      return result
    }

    let exact = groups.filter { !$0.2 && $0.0.count == count }
    if let first = exact.first {
      result.bestReading = first.0
      append(first.1[0], first.0)
    }
    if exact.isEmpty, let decoded {
      append(decoded, mask)
    } else if exact.isEmpty, let joined = segment(mask: mask, digits: digits) {
      result.bestReading = joined.reading
      append(joined.text, joined.key)
    }
    for group in exact.prefix(2) { append(group.1[0], group.0) }
    if let first = exact.first {
      for word in first.1.prefix(3) { append(word, first.0) }
    }
    let initials = groups.filter { $0.2 }
    for group in initials.prefix(exact.isEmpty ? 4 : 1) {
      append(group.1[0], group.0, .shortcut)
    }
    for group in groups where !group.2 {
      for word in group.1.prefix(5) { append(word, group.0) }
    }
    for group in groups {
      for word in group.1 { append(word, group.0, group.2 ? .shortcut : nil) }
    }
    if result.bestReading.isEmpty { result.bestReading = groups.first?.0 ?? "" }
    return result
  }

  /// Dynamic programming over digit ranges, never a Cartesian product of key letters.
  func segment(mask: String, digits: String) -> (text: String, key: String, reading: String)? {
    let codes = Array(digits.utf8)
    let literal = Array(mask.utf8)
    let n = codes.count
    guard n > 0, n <= Pinyin.maxInput, literal.count == n else { return nil }
    typealias Path = (text: String, key: String, reading: String, cost: Int)
    var best = [Path?](repeating: nil, count: n + 1)
    best[n] = ("", "", "", 0)
    for start in (0..<n).reversed() {
      for end in (start + 1...min(start + 24, n)).reversed() {
        guard let tail = best[end], tail.cost + 1 < (best[start]?.cost ?? Int.max) else { continue }
        let number = String(decoding: codes[start..<end], as: UTF8.self)
        let constraint = String(decoding: literal[start..<end], as: UTF8.self)
        guard
          let key = index.words("p" + number).first(where: { Self.matches($0, mask: constraint) }),
          let word = dictionary.direct(key, limit: 1).first
        else { continue }
        best[start] = (
          word + tail.text, key + tail.key, key + (tail.reading.isEmpty ? "" : " " + tail.reading),
          tail.cost + 1
        )
        if end == n { break }
      }
    }
    guard let path = best[0] else { return nil }
    return (path.text, path.key, path.reading)
  }
}
