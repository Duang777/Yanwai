import Foundation

struct Candidate: Hashable {
  let text: String
  let consumed: Int
}

struct Pinyin {
  static let maxInput = 160
  private let bytes: [UInt8]
  private let rows: [String: Range<Int>]
  private let longest: Int

  // Index the word ranges without materializing every candidate on the first keypress.
  init(tsv: String) {
    let bytes = Array(tsv.utf8)
    var rows = [String: Range<Int>]()
    var longest = 0
    var start = 0
    var separator = 0
    for i in 0...bytes.count {
      if i == bytes.count || bytes[i] == 10 {
        if start < separator, separator + 1 < i {
          let key = String(decoding: bytes[start..<separator], as: UTF8.self)
          rows[key] = (separator + 1)..<i
          longest = max(longest, separator - start)
        }
        start = i + 1
      } else if bytes[i] == 9 {
        separator = i
      }
    }
    self.bytes = bytes
    self.rows = rows
    self.longest = longest
  }

  static let bundled: Pinyin = {
    guard let path = Bundle.main.url(forResource: "Pinyin", withExtension: "tsv"),
      let data = try? String(contentsOf: path, encoding: .utf8)
    else { return Pinyin(tsv: "") }
    return Pinyin(tsv: data)
  }()

  static let shortcuts: Pinyin = {
    guard let path = Bundle.main.url(forResource: "PinyinShortcuts", withExtension: "tsv"),
      let data = try? String(contentsOf: path, encoding: .utf8)
    else { return Pinyin(tsv: "") }
    return Pinyin(tsv: data)
  }()

  var spellings: Dictionary<String, Range<Int>>.Keys { rows.keys }

  func rowID(_ key: String) -> Int? { rows[key]?.lowerBound }

  func direct(_ key: String, limit: Int = 12) -> [String] {
    guard let range = rows[key] else { return [] }
    return bytes[range].split(separator: 32).prefix(limit).map {
      String(decoding: $0, as: UTF8.self)
    }
  }

  func candidates(_ input: String, decoded: String? = nil) -> [Candidate] {
    let keys = Array(input.utf8)
    let count = keys.count
    guard (1...Self.maxInput).contains(count), longest > 0,
      keys.allSatisfy({ (97...122).contains($0) })
    else { return [] }

    // For each suffix keep the shortest segmentation. A tie prefers a longer first word.
    var best = [(text: String, cost: Int)?](repeating: nil, count: count + 1)
    best[count] = ("", 0)
    var groups = [[Candidate]]()
    // The sentence decoder already found a complete path. Still return all prefix
    // groups, but don't run a second suffix search on the same spelling.
    let reuse = decoded != nil && rows[input] == nil
    for start in (0..<(reuse ? 1 : count)).reversed() {
      for end in (start + 1...min(count, start + longest)).reversed() {
        let rest = best[end]
        let improves = rest.map { $0.cost + 1 < (best[start]?.cost ?? Int.max) } ?? false
        guard start == 0 || improves,
          let range = rows[String(decoding: keys[start..<end], as: UTF8.self)]
        else { continue }
        let line = bytes[range]
        if start == 0 {
          groups.append(
            line.split(separator: 32).map {
              Candidate(text: String(decoding: $0, as: UTF8.self), consumed: end)
            })
        }
        if improves, let rest {
          let word = String(decoding: line.prefix { $0 != 32 }, as: UTF8.self)
          best[start] = (word + rest.text, rest.cost + 1)
        }
      }
    }

    // Surface partial matches before the long tail of homophones.
    let full = (reuse ? decoded : best[0]?.text).map { Candidate(text: $0, consumed: count) }
    var result = full.map { [$0] } ?? []
    for group in groups { result.append(contentsOf: group.prefix(6).filter { $0 != full }) }
    for group in groups { result.append(contentsOf: group.dropFirst(6).filter { $0 != full }) }
    return result
  }
}
