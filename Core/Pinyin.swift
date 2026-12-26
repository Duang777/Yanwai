import Foundation

struct Candidate: Equatable, Hashable {
  let text: String
  let consumed: Int
}

struct Pinyin {
  private let index: [String: [String]]

  init(tsv: String) {
    var entries = [String: [String]]()
    for line in tsv.split(separator: "\n") {
      let pair = line.split(separator: "\t", maxSplits: 1)
      if pair.count == 2 {
        entries[String(pair[0])] = pair[1].split(separator: " ").map(String.init)
      }
    }
    index = entries
  }

  static let bundled: Pinyin = {
    guard let path = Bundle.main.url(forResource: "Pinyin", withExtension: "tsv"),
      let data = try? String(contentsOf: path, encoding: .utf8)
    else { return Pinyin(tsv: "") }
    return Pinyin(tsv: data)
  }()

  func candidates(_ input: String) -> [Candidate] {
    guard !input.isEmpty, input.count <= 48 else { return [] }
    let keys = Array(input)
    let count = keys.count
    // Best complete segmentation, preferring fewer words and longer first matches.
    var best = [(text: String, cost: Int)?](repeating: nil, count: count + 1)
    best[count] = ("", 0)
    var groups = [(Int, [String])]()
    for start in (0..<count).reversed() {
      for end in (start + 1...min(count, start + 24)).reversed() {
        guard let words = index[String(keys[start..<end])], let word = words.first else { continue }
        if start == 0 { groups.append((end, words)) }
        if let rest = best[end], rest.cost + 1 < (best[start]?.cost ?? Int.max) {
          best[start] = (word + rest.text, rest.cost + 1)
        }
      }
    }
    var result = [Candidate]()
    if let full = best[0] { result.append(Candidate(text: full.text, consumed: count)) }
    for offset in [0, 6] {
      for (length, words) in groups {
        let slice = offset == 0 ? words.prefix(6) : words.dropFirst(6)
        for word in slice {
          let candidate = Candidate(text: word, consumed: length)
          if candidate != result.first { result.append(candidate) }
        }
      }
    }
    return result
  }
}
