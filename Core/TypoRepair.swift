import Foundation

struct RepairQuery: Equatable, Sendable {
  let raw: String
  let revision: Int
  let previousWord: String
}

struct RepairSuggestion: Identifiable, Sendable {
  struct Edit: Identifiable, Sendable {
    // Offsets refer to the original keys, even if the first edit changes length.
    let start: Int
    let raw, replacement: String
    let word: String
    var id: Int { start }
    var end: Int { start + raw.utf8.count }
  }

  let query: RepairQuery
  let corrected: String
  let edits: [Edit]
  let path: SentencePath
  var text: String { path.text }
  var id: String { corrected }

  fileprivate init?(query: RepairQuery, edits: [Edit], path: SentencePath, number: Bool) {
    guard (1...2).contains(edits.count) else { return nil }
    var cursor = 0
    var fixed = ""
    for edit in edits {
      guard edit.start >= cursor, edit.raw != edit.replacement,
        query.raw.dropFirst(edit.start).hasPrefix(edit.raw)
      else { return nil }
      fixed += query.raw.dropFirst(cursor).prefix(edit.start - cursor) + edit.replacement
      cursor = edit.end
    }
    fixed += query.raw.dropFirst(cursor)
    let spelling = path.parts.map(\.spelling).joined()
    guard fixed.count <= Pinyin.maxInput, fixed != query.raw,
      fixed == (number ? KeypadIndex.code(spelling) : spelling)
    else { return nil }
    self.query = query
    self.corrected = fixed
    self.edits = edits
    self.path = path
  }

  func correctedCaret(_ original: Int) -> Int {
    var offset = original
    for edit in edits {
      let difference = CommitReview.difference(from: edit.raw, to: edit.replacement)
      let left = edit.start + difference.prefix
      let right = edit.end - difference.suffix
      if original < left { break }
      if original >= right { offset += edit.replacement.count - edit.raw.count }
    }
    return max(0, min(offset, corrected.count))
  }
}

/// Exact, one-edit and two-edit hypotheses have independent budgets.
/// A second slip must be separated from the first by at least one exact word.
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

  private struct Route {
    var score = 0
    var words = [Word]()
    var edits = [RepairSuggestion.Edit]()
  }

  private func alternatives(_ key: String, table: [String: [Word]]) -> [(String, Int)] {
    var found = [(String, Int)]()
    var seen = Set([key])
    func offer(_ form: String, _ penalty: Int) {
      if table[form] != nil && seen.insert(form).inserted { found.append((form, penalty)) }
    }
    // A dropped key may leave only two digits of a three-key syllable.
    // Restrict these short spans to insertion alone.
    if key.utf8.count == 2 { return (shortened[key] ?? []).map { ($0, 3) } }
    var keys = Array(key.utf8)
    for i in keys.indices where i > 0 && keys[i - 1] != keys[i] {
      keys.swapAt(i - 1, i)
      offer(String(decoding: keys, as: UTF8.self), 0)
      keys.swapAt(i - 1, i)
    }
    for match in shortened[key] ?? [] { offer(match, 2) }
    for i in keys.indices {
      let signature = String(decoding: keys[..<i] + keys[(i + 1)...], as: UTF8.self)
      if keys.count > 3 {
        offer(signature, i > 0 && keys[i - 1] == keys[i] ? 0 : 2)
      }
      // Any same-length dictionary word differing at this position must
      // share the same deletion signature. Skip impossible neighbor scans.
      guard shortened[signature] != nil else { continue }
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
    func extend(_ route: Route, _ word: Word) -> Route {
      let last = route.words.last
      let prior = last?.text ?? query.previousWord
      let tag = last?.tag ?? model.classes[prior] ?? ""
      let before = route.words.count >= 2 ? route.words[route.words.count - 2] : nil
      var result = route
      result.score +=
        model.transition(from: prior, tag: tag, to: word, before: before) - 7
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
      return result
    }
    func prune(_ paths: [Route]) -> [Route] {
      Array(paths.sorted { $0.score > $1.score }.prefix(6))
    }
    var cache = [String: [(String, Int)]]()
    func corrections(from start: Int, to end: Int, prefixes: [Route], into column: inout [Route]) {
      let raw = String(decoding: bytes[start..<end], as: UTF8.self)
      let options: [(String, Int)]
      if let cached = cache[raw] {
        options = cached
      } else {
        options = alternatives(raw, table: table)
        cache[raw] = options
      }
      for (replacement, penalty) in options {
        for word in (table[replacement] ?? []).prefix(5) {
          let edit = RepairSuggestion.Edit(
            start: start, raw: raw, replacement: replacement, word: word.text)
          for route in prefixes.prefix(2) {
            var next = extend(route, word)
            next.score -= penalty
            next.edits.append(edit)
            column.append(next)
          }
        }
      }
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
      exact[start] = Array(prefixes.prefix(2))
      repaired[start].removeAll()
      guard !prefixes.isEmpty, count - start >= 3 else { continue }
      for end in (start + 3)...min(count, start + longest + 1) where reachable[end] {
        corrections(from: start, to: end, prefixes: prefixes, into: &repaired[end])
      }
    }
    let bestExact = exact[count].map(\.score).max()
    var candidates = repaired[count]
    // A digit sequence can still form a spurious single-edit sentence.
    // Compare both in that case, but keep the letter path fast when unambiguous.
    if (18...96).contains(count), number || candidates.isEmpty {
      var twice = [[Route]](repeating: [], count: count + 1)
      // Reuse the exact prefixes and suffixes. The middle must contain
      // at least one unchanged word, so we never edit one word twice.
      var middle = [[Route]](repeating: [], count: count + 1)
      for start in 0..<count {
        if Task.isCancelled { return [] }
        let bridge = prune(middle[start])
        let finished = prune(twice[start])
        for word in edges[start] {
          let end = start + word.spelling.utf8.count
          if reachable[end] {
            for route in finished { twice[end].append(extend(route, word)) }
          }
          if count - end >= 2 {
            for route in bridge { middle[end].append(extend(route, word)) }
          }
        }
        middle[start].removeAll()
        twice[start].removeAll()
        guard count - start >= 2 else { continue }
        let ready = bridge.filter { ($0.edits.first?.end ?? start) < start }
        guard !exact[start].isEmpty || !ready.isEmpty else { continue }
        for end in (start + 2)...min(count, start + longest + 1) {
          if reachable[end] && !ready.isEmpty {
            corrections(from: start, to: end, prefixes: ready, into: &twice[end])
          }
          if !exact[start].isEmpty, count - end >= 3, !edges[end].isEmpty {
            corrections(from: start, to: end, prefixes: exact[start], into: &middle[end])
          }
        }
      }
      for var route in twice[count] {
        route.score -= 5
        candidates.append(route)
      }
    }
    var results = [RepairSuggestion]()
    var unique = Set<String>()
    for route in candidates.sorted(by: { $0.score > $1.score }) where route.words.count > 1 {
      if let bestExact, route.score < bestExact + 4 { break }
      // A numeric edit can turn 明天 into 明晚 before an existing time of day.
      // Suppress incompatible adjacent periods instead of suggesting both.
      let invalidTime = zip(route.words, route.words.dropFirst()).contains { current, next in
        next.tag == "period"
          && (current.tag == "period" || ["今晚", "明晚", "昨晚", "明早", "今早"].contains(current.text))
      }
      if invalidTime { continue }
      var offset = 0
      let parts = route.words.map { word in
        defer { offset += word.spelling.count }
        return SentencePart(id: offset, spelling: word.spelling, text: word.text)
      }
      let path = SentencePath(parts: parts)
      guard
        let item = RepairSuggestion(query: query, edits: route.edits, path: path, number: number),
        !results.contains(where: { $0.corrected == item.corrected }),
        unique.insert(path.text).inserted
      else { continue }
      results.append(item)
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
