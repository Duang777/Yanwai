import Foundation

struct RepairQuery: Equatable, Sendable {
  let raw: String
  let revision: Int
  let previousWord: String
}

struct RepairSuggestion: Identifiable, Sendable {
  let query: RepairQuery
  let corrected: String
  let oldKeys, newKeys: String
  let path: SentencePath
  var text: String { path.text }
  var id: String { corrected }

  fileprivate init(
    query: RepairQuery, corrected: String, oldKeys: String, newKeys: String, path: SentencePath
  ) {
    self.query = query
    self.corrected = corrected
    self.oldKeys = oldKeys
    self.newKeys = newKeys
    self.path = path
  }
}

/// Work only on fully segmented sentences with one possible typing slip.
/// Exact paths and typo paths have independent budgets. No editing of the host.
struct TypoRepair: Sendable {
  private typealias Word = Conversation.Word
  private let model: Conversation
  private let shortened: [String: [String]]
  private let adjacent: [UInt8: [UInt8]]
  private let longest: Int

  init(model: Conversation) {
    self.model = model
    var variants = [String: [String]]()
    var longest = 0
    for keys in [model.readings.keys, model.digits.keys] {
      for key in keys.sorted() where key.count >= 3 {
        let bytes = Array(key.utf8)
        longest = max(longest, bytes.count)
        for i in bytes.indices where i == 0 || bytes[i - 1] != bytes[i] {
          let part = String(decoding: bytes[..<i] + bytes[(i + 1)...], as: UTF8.self)
          variants[part, default: []].append(key)
        }
      }
    }
    self.shortened = variants
    self.longest = longest
    var nearby = [UInt8: [UInt8]]()
    for layout in [["qwertyuiop", "asdfghjkl", "zxcvbnm"], ["123", "456", "789"]] {
      for (row, line) in layout.enumerated() {
        for (column, key) in line.utf8.enumerated() {
          for (r, other) in layout.enumerated() where abs(r - row) <= 1 {
            for (c, neighbor) in other.utf8.enumerated()
            where abs(c - column) <= 1 && key != neighbor && neighbor != 49 {
              nearby[key, default: []].append(neighbor)
            }
          }
        }
      }
    }
    self.adjacent = nearby
  }

  private struct Change {
    let start: Int
    let raw, replacement: String
    let penalty: Int
  }

  private struct Route {
    var score = 0
    var words = [Word]()
    var change: Change?
  }

  private func alternatives(_ key: String, table: [String: [Word]]) -> [(String, Int)] {
    var found = [(String, Int)]()
    var seen = Set([key])
    func offer(_ form: String, _ penalty: Int) {
      if table[form] != nil && seen.insert(form).inserted { found.append((form, penalty)) }
    }
    var keys = Array(key.utf8)
    for i in keys.indices where i > 0 && keys[i - 1] != keys[i] {
      keys.swapAt(i - 1, i)
      offer(String(decoding: keys, as: UTF8.self), 0)
      keys.swapAt(i - 1, i)
    }
    for match in shortened[key] ?? [] { offer(match, 2) }
    for i in keys.indices {
      if keys.count > 3 {
        offer(
          String(decoding: keys[..<i] + keys[(i + 1)...], as: UTF8.self),
          i > 0 && keys[i - 1] == keys[i] ? 0 : 2)
      }
      let original = keys[i]
      for neighbor in adjacent[original] ?? [] {
        keys[i] = neighbor
        offer(String(decoding: keys, as: UTF8.self), 3)
      }
      keys[i] = original
    }
    return found
  }

  func suggestions(_ query: RepairQuery) -> [RepairSuggestion] {
    let bytes = Array(query.raw.utf8)
    let count = bytes.count
    let number = bytes.allSatisfy { (50...57).contains($0) }
    guard (9...Pinyin.maxInput).contains(count), longest >= 3,
      number || bytes.allSatisfy({ (97...122).contains($0) })
    else { return [] }
    let table = number ? model.digits : model.readings
    var edges = [[Word]](repeating: [], count: count)
    var reachable = [Bool](repeating: false, count: count + 1)
    reachable[count] = true
    for start in (0..<count).reversed() {
      if Task.isCancelled { return [] }
      for end in (start + 1)...min(count, start + longest) {
        let key = String(decoding: bytes[start..<end], as: UTF8.self)
        guard let words = table[key] else { continue }
        edges[start].append(contentsOf: words.prefix(8))
        if reachable[end] { reachable[start] = true }
      }
    }
    // On nine keys a typo often still spells something. Require a clear score
    // improvement over that interpretation instead of discarding every such case.
    if reachable[0] && !number { return [] }

    var exact = [[Route]](repeating: [], count: count + 1)
    var repaired = exact
    exact[0] = [Route()]
    func extend(_ route: Route, _ word: Word, change: Change? = nil) -> Route {
      let last = route.words.last
      let prior = last?.text ?? query.previousWord
      let tag = last?.tag ?? model.classes[prior] ?? ""
      let before = route.words.count >= 2 ? route.words[route.words.count - 2] : nil
      var result = route
      result.score +=
        model.transition(from: prior, tag: tag, to: word, before: before) - 7
        - (change?.penalty ?? 0)
      if let cues = model.cues[word.text] {
        var index = route.words.count
        result.score += cues.score {
          defer { index -= 1 }
          if index > 0 { return route.words[index - 1] }
          guard index == 0, !query.previousWord.isEmpty else { return nil }
          return Word(
            text: query.previousWord, spelling: "", tag: model.classes[query.previousWord] ?? "")
        }
      }
      result.words.append(word)
      result.change = change ?? route.change
      return result
    }
    func prune(_ paths: [Route]) -> [Route] {
      Array(paths.sorted { $0.score > $1.score }.prefix(6))
    }
    for start in 0..<count {
      if Task.isCancelled { return [] }
      let prefixes = prune(exact[start])
      let priorRepairs = prune(repaired[start])
      for word in edges[start] {
        let end = start + word.spelling.utf8.count
        for route in prefixes { exact[end].append(extend(route, word)) }
        if reachable[end] {
          for route in priorRepairs { repaired[end].append(extend(route, word)) }
        }
      }
      exact[start].removeAll()
      repaired[start].removeAll()
      guard !prefixes.isEmpty, count - start >= 3 else { continue }
      for end in (start + 3)...min(count, start + longest + 1) where reachable[end] {
        let raw = String(decoding: bytes[start..<end], as: UTF8.self)
        for (replacement, penalty) in alternatives(raw, table: table) {
          let change = Change(start: start, raw: raw, replacement: replacement, penalty: penalty)
          for word in (table[replacement] ?? []).prefix(5) {
            for route in prefixes.prefix(2) {
              repaired[end].append(extend(route, word, change: change))
            }
          }
        }
      }
    }
    let bestExact = exact[count].map(\.score).max()
    var results = [RepairSuggestion]()
    var unique = Set<String>()
    for route in repaired[count].sorted(by: { $0.score > $1.score }) where route.words.count > 1 {
      if let bestExact, route.score < bestExact + 4 { break }
      guard let edit = route.change else { continue }
      // A numeric edit can turn 明天 into 明晚 before an existing time of day.
      // Suppress incompatible adjacent periods instead of suggesting both.
      let invalidTime = zip(route.words, route.words.dropFirst()).contains { current, next in
        next.tag == "period"
          && (current.tag == "period" || ["今晚", "明晚", "昨晚", "明早", "今早"].contains(current.text))
      }
      if invalidTime { continue }
      let fixed =
        String(query.raw.prefix(edit.start)) + edit.replacement
        + query.raw.dropFirst(edit.start + edit.raw.count)
      guard fixed.count <= Pinyin.maxInput, !results.contains(where: { $0.corrected == fixed })
      else { continue }
      var offset = 0
      let parts = route.words.map { word in
        defer { offset += word.spelling.count }
        return SentencePart(id: offset, spelling: word.spelling, text: word.text)
      }
      let path = SentencePath(parts: parts)
      guard unique.insert(path.text).inserted else { continue }
      results.append(
        RepairSuggestion(
          query: query, corrected: fixed, oldKeys: edit.raw, newKeys: edit.replacement, path: path))
      if results.count == 3 { break }
    }
    return results
  }
}

actor RepairWorker {
  static let shared = RepairWorker()
  private var engine: TypoRepair?

  func suggestions(_ query: RepairQuery) -> [RepairSuggestion] {
    if Task.isCancelled { return [] }
    if engine == nil { engine = TypoRepair(model: .shared) }
    return engine?.suggestions(query) ?? []
  }
}
