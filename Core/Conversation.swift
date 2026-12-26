import Foundation

/// An offline word graph shared by the two layouts. Classes and suggestions are generated
/// from reviewable text resources; they never contain the user's typing history.
struct Conversation {
  static let shared: Self = {
    guard let url = Bundle.main.url(forResource: "Context", withExtension: "tsv"),
      let data = try? String(contentsOf: url, encoding: .utf8)
    else { return Self(tsv: "") }
    return Self(tsv: data)
  }()
  struct Word: Hashable {
    let text, spelling, tag: String
  }
  var readings = [String: [Word]]()
  var digits = [String: [Word]]()
  var classes = [String: String]()
  var links = [String: Set<String>]()
  var continuations = [String: [String]]()

  init(tsv: String) {
    for line in tsv.split(separator: "\n") {
      let fields = line.split(separator: "\t").map(String.init)
      guard fields.count >= 3 else { continue }
      if fields[0] == "+" {
        continuations[fields[1]] = Array(fields.dropFirst(2))
        continue
      }
      let tag = fields[0]
      links[tag] = Set(fields[1].split(separator: ",").map(String.init))
      for term in fields[2].split(separator: " ") {
        let pair = term.split(separator: "/").map(String.init)
        guard pair.count == 2 else { continue }
        let word = Word(text: pair[0], spelling: pair[1], tag: tag)
        classes[word.text] = tag
        readings[word.spelling, default: []].append(word)
        digits[KeypadIndex.code(word.spelling), default: []].append(word)
      }
    }
  }

  func previousWord(_ context: String) -> String {
    for n in (1...6).reversed() where n <= context.count {
      let text = String(context.suffix(n))
      if classes[text] != nil { return text }
    }
    return ""
  }

  func next(_ text: String, personal: [String]) -> [String] {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard let last = trimmed.last, last.isLetter, !trimmed.contains(where: \.isNumber),
      !trimmed.contains("@"), !trimmed.contains("://")
    else { return [] }
    let clause = String(
      trimmed.split(whereSeparator: { $0.isPunctuation || $0.isNewline }).last ?? ""
    ).trimmingCharacters(in: .whitespaces)
    guard !clause.isEmpty else { return [] }
    let english = MixedInput.latin(last)
    var seen = Set<String>()
    var results = [String]()
    func add(_ item: String) {
      guard item.isSingleLineInput, seen.insert(item).inserted, !clause.hasSuffix(item) else {
        return
      }
      results.append(item)
    }
    if clause.count >= 2 {
      for phrase in personal where phrase.hasPrefix(clause) && phrase.count > clause.count {
        add(String(phrase.dropFirst(clause.count)).trimmingCharacters(in: .whitespaces))
      }
    }
    let key = english ? clause.lowercased() : clause
    for length in (1...min(key.count, 24)).reversed() {
      if english, length < key.count, key.dropLast(length).last?.isLetter == true { continue }
      let suffix = String(key.suffix(length))
      if let suggestions = continuations[suffix] {
        for word in suggestions { add(word) }
        break
      }
    }
    return Array(results.prefix(6))
  }

  func related(_ word: String) -> [String] {
    switch classes[word] {
    case "day": return ["今天", "明天", "后天", "周末", "下周一", "下周五"]
    case "period": return ["上午", "下午", "晚上", "中午", "早上", "傍晚"]
    case "clock":
      let hour = ["一", "两", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二"]
      let current = hour.firstIndex { word.hasPrefix($0 + "点") } ?? 8
      return [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6].flatMap { delta -> [String] in
        let value = hour[(current + delta + 12) % 12] + "点"
        return [value, value + "半"]
      }
    case "place": return ["公司", "会议室", "办公室", "地铁站", "家里", "学校", "咖啡馆", "餐厅"]
    default: return []
    }
  }

  func transition(from text: String, tag: String, to word: Word) -> Int {
    guard !tag.isEmpty else { return 0 }
    var score = links[tag]?.contains(word.tag) == true ? 4 : 0
    if continuations[text]?.contains(word.text) == true { score += 2 }
    if tag == "at" && word.tag == "place" { score += 2 }
    return score
  }
}

struct SentencePart: Identifiable, Equatable {
  let id: Int
  let spelling: String
  var text: String
}

struct SentencePath {
  var parts: [SentencePart]
  var text: String { parts.map(\.text).joined() }
  var consumed: Int { parts.last.map { $0.id + $0.spelling.utf8.count } ?? 0 }
}

/// Each column retains a small beam of plausible endings. Appending a key only builds
/// one new column; an edit invalidates the suffix starting at the first changed key.
struct SentenceDecoder {
  private struct State {
    let score: Int
    let previous: Int
    let word: Conversation.Word
  }
  private var columns = [[State]]()
  private var keys = [UInt8]()
  private var prior = ""
  private var numeric = false

  mutating func paths(
    input: String, context: String, model: Conversation, dictionary: Pinyin, index: KeypadIndex
  ) -> [SentencePath] {
    guard !input.isEmpty, input.utf8.count <= Pinyin.maxInput, !model.readings.isEmpty else {
      self = Self()
      return []
    }
    let chars = Array(input.utf8)
    let numberMode = input.contains(where: \.isNumber)
    let initial = model.previousWord(context)
    if columns.isEmpty || numeric != numberMode || prior != initial {
      keys = []
      columns = [
        [
          State(
            score: 0, previous: 0,
            word: .init(text: initial, spelling: "", tag: model.classes[initial] ?? ""))
        ]
      ]
      prior = initial
      numeric = numberMode
    }
    let shared = zip(keys, chars).prefix { $0 == $1 }.count
    columns.removeLast(columns.count - shared - 1)
    keys = chars
    let codes = numberMode ? Array(KeypadIndex.code(input).utf8) : chars
    for position in shared..<keys.count {
      let end = position + 1
      var best = [State]()
      for start in max(0, end - 20)..<end where !columns[start].isEmpty {
        let key = String(decoding: codes[start..<end], as: UTF8.self)
        let mask = numberMode ? String(decoding: chars[start..<end], as: UTF8.self) : key
        var words =
          numberMode
          ? (model.digits[key] ?? []).filter { NineKey.matches($0.spelling, mask: mask) }
          : model.readings[key] ?? []
        if words.isEmpty {
          let reading =
            numberMode
            ? index.words("p" + key).first(where: { NineKey.matches($0, mask: mask) }) : key
          guard let reading, let text = dictionary.direct(reading, limit: 1).first else { continue }
          words = [.init(text: text, spelling: reading, tag: "")]
        }
        for (rank, word) in words.prefix(16).enumerated() {
          var winner = Int.min
          var previous = 0
          for (slot, item) in columns[start].enumerated() {
            let score =
              item.score + model.transition(from: item.word.text, tag: item.word.tag, to: word)
            if score > winner {
              winner = score
              previous = slot
            }
          }
          let cost = word.tag.isEmpty ? 13 + word.text.count : 7 + min(3, rank)
          best.append(State(score: winner - cost, previous: previous, word: word))
        }
      }
      best.sort { $0.score > $1.score }
      var endings = Set<Conversation.Word>()
      columns.append(Array(best.filter { endings.insert($0.word).inserted }.prefix(6)))
    }
    var results = [SentencePath]()
    var seen = Set<String>()
    // Keep the last complete stretch selectable while the user is spelling the next syllable.
    var boundary = chars.count
    while columns[boundary].isEmpty && boundary > 0 && chars.count - boundary < 6 { boundary -= 1 }
    guard boundary > 0, boundary == chars.count || boundary >= 10 else { return [] }
    let final = columns[boundary]
    func endScore(_ state: State) -> Int {
      state.score
        + (["吗", "吧", "呢"].contains(state.word.text) && state.word.spelling.utf8.count < chars.count
          ? 5 : 0)
    }
    for i in final.indices.sorted(by: { endScore(final[$0]) > endScore(final[$1]) }) {
      var end = boundary
      var slot = i
      var parts = [SentencePart]()
      var known = 0
      while end > 0 {
        let step = columns[end][slot]
        if !step.word.tag.isEmpty { known += 1 }
        end -= step.word.spelling.utf8.count
        parts.append(.init(id: end, spelling: step.word.spelling, text: step.word.text))
        slot = step.previous
      }
      guard known >= 2 || (parts.count == 1 && !initial.isEmpty && known == 1) else { continue }
      let path = SentencePath(parts: parts.reversed())
      if seen.insert(path.text).inserted { results.append(path) }
      if results.count == 3 { break }
    }
    return results
  }
}
