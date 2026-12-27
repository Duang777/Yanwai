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
  var syllables = [String: String]()
  var initials = [String: String]()
  var readings = [String: [Word]]()
  var digits = [String: [Word]]()
  var primaryReading = [String: String]()
  var classes = [String: String]()
  var links = [String: Set<String>]()
  var continuations = [String: [String]]()

  struct Cues {
    var weights = [String: (distance: Int, score: Int)]()
    var limit = 1

    /// Combine immediate grammar with the nearest topical clue, stopping at a new day.
    func score(previous: () -> Word?) -> Int {
      var immediate = 0
      for distance in 1...limit {
        guard let word = previous() else { break }
        if let cue = weights[word.text], distance <= cue.distance {
          if cue.distance > 1 { return immediate + cue.score }
          immediate = cue.score
        }
        if word.tag == "day" { break }
      }
      return immediate
    }
  }
  private(set) var cues = [String: Cues]()

  private var rowIDs = [String: Int]()

  let extended: ExtendedLexicon
  init(tsv: String, extended: ExtendedLexicon = .bundled) {
    self.extended = extended
    for line in tsv.split(separator: "\n") {
      let fields = line.split(separator: "\t").map(String.init)
      guard fields.count >= 3 else { continue }
      if fields[0] == "@" {
        guard fields.count == 5, let score = Int(fields[1]), (-12...12).contains(score),
          let distance = Int(fields[2]), (1...8).contains(distance)
        else { continue }
        for word in fields[4].split(separator: ",").map(String.init) {
          var entry = cues[word] ?? Cues()
          entry.limit = max(entry.limit, distance)
          for cue in fields[3].split(separator: ",") {
            entry.weights[String(cue)] = (distance, score)
          }
          cues[word] = entry
        }
        continue
      }
      if fields[0] == "+" {
        rowIDs[fields[1]] = rowIDs.count
        continuations[fields[1]] = Array(fields.dropFirst(2))
        continue
      }
      let tag = fields[0]
      links[tag] = Set(fields[1].split(separator: ",").map(String.init))
      for term in fields[2].split(separator: " ") {
        let pair = term.split(separator: "/").map(String.init)
        guard (2...4).contains(pair.count) else { continue }
        if pair.count >= 3 { initials[pair[0]] = pair[2] }
        if pair.count == 4 { syllables[pair[0]] = pair[3] }
        let word = Word(text: pair[0], spelling: pair[1], tag: tag)
        primaryReading[word.text] = word.spelling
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

  // Swift classifies 一 and 九 as numbers too. Only local prediction may continue
  // past common time and quantity expressions. Network eligibility remains separate.
  private func allowsLocalContext(_ text: String) -> Bool {
    guard !["验证码", "密码", "口令", "卡号", "手机号", "账号", "电话号"].contains(where: text.contains) else {
      return false
    }
    let units = "点时分秒年月日号周天个次份家张杯条会下起块件种些直定样路边遍刻"
    let chars = Array(text)
    var offset = 0
    while offset < chars.count {
      guard chars[offset].isNumber else {
        offset += 1
        continue
      }
      let start = offset
      while offset < chars.count && chars[offset].isNumber {
        guard "一二三四五六七八九十两".contains(chars[offset]) else { return false }
        offset += 1
      }
      let length = offset - start
      let weekday = length == 1 && start > 0 && "周期拜".contains(chars[start - 1])
      guard length <= 2, length != 2 || chars[start] == "十" || chars[start + 1] == "十",
        weekday || (offset < chars.count && units.contains(chars[offset]))
      else { return false }
    }
    return true
  }

  private func context(_ text: String) -> (clause: String, key: String?)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard let last = trimmed.last, allowsLocalContext(trimmed),
      !trimmed.contains("@"), !trimmed.contains("://")
    else { return nil }
    if sentenceSituation(trimmed) != nil { return (trimmed, nil) }
    guard last.isLetter, !ArrivalPlan.endsInDelay(trimmed) else { return nil }
    let clause = String(
      trimmed.split(whereSeparator: { $0.isPunctuation || $0.isNewline }).last ?? ""
    ).trimmingCharacters(in: .whitespaces)
    guard !clause.isEmpty else { return nil }
    // A report such as 他说，如果明天下雨 must not turn into our own plan.
    if clause != trimmed, sentenceSituation(clause) != nil { return nil }
    let english = MixedInput.latin(last)
    let key = english ? clause.lowercased() : clause
    for length in (1...min(key.count, 24)).reversed() {
      if english, length < key.count, key.dropLast(length).last?.isLetter == true { continue }
      let suffix = String(key.suffix(length))
      if continuations[suffix] != nil { return (clause, suffix) }
    }
    return (clause, nil)
  }

  func predictionID(_ word: String, after text: String) -> (row: Int, column: Int)? {
    guard !text.contains(where: \.isNumber), let (clause, key) = context(text) else { return nil }
    if let scene = situation(in: clause), let column = scene.options.firstIndex(of: word) {
      return (scene.rawValue, column)
    }
    guard let key, let row = rowIDs[key], let column = continuations[key]?.firstIndex(of: word)
    else { return nil }
    return (row, column)
  }

  func next(_ text: String, personal: [String], memory: PredictionMemory? = nil) -> [String] {
    guard let (clause, key) = context(text) else { return [] }
    var seen = Set<String>()
    var results = [String]()
    func add(_ item: String) {
      guard item.isSingleLineInput, seen.insert(item).inserted, !clause.hasSuffix(item) else {
        return
      }
      results.append(item)
    }
    if clause.count >= 2 && !text.contains(where: \.isNumber) {
      for phrase in personal where phrase.hasPrefix(clause) && phrase.count > clause.count {
        add(String(phrase.dropFirst(clause.count)).trimmingCharacters(in: .whitespaces))
      }
    }
    if let scene = situation(in: clause) {
      for word in memory?.ranked(scene.options, row: scene.rawValue) ?? scene.options { add(word) }
    }
    if let key, let words = continuations[key] {
      for word in memory?.ranked(words, row: rowIDs[key]) ?? words { add(word) }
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

  /// Narrow ambiguities where changing a single word may change a plan.
  /// Recheck each position against the raw mask, including letters typed on QWERTY.
  func switches(for path: SentencePath, mask: String) -> [WordSwitch] {
    let numeric = mask.contains(where: \.isNumber)
    return path.parts.compactMap { part in
      if !numeric {
        guard part.spelling.hasSuffix("ta") else { return nil }
        let others = (readings[part.spelling] ?? []).filter {
          isRelatedChoice(part.text, $0.text) && $0.text != part.text
        }
        return others.isEmpty ? nil : WordSwitch(part: part, choices: others)
      }
      guard let tag = classes[part.text],
        ["clock", "period", "weather", "meal", "food", "travel"].contains(tag)
          || ["早", "晚"].contains(part.text)
      else {
        return nil
      }
      let raw = String(mask.dropFirst(part.id).prefix(part.spelling.count))
      let code = KeypadIndex.code(part.spelling)
      var seen = Set([part.text])
      let others = (digits[code] ?? []).filter { item in
        let same =
          (item.tag == tag && part.text.count >= 2) || Set([item.text, part.text]) == ["下午", "下雨"]
          || Set([item.text, part.text]) == ["早", "晚"]
        return same && NineKey.matches(item.spelling, mask: raw) && seen.insert(item.text).inserted
      }
      guard !others.isEmpty else { return nil }
      return WordSwitch(part: part, choices: others)
    }
  }

  func transition(from text: String, tag: String, to word: Word, before: Word? = nil) -> Int {
    guard !tag.isEmpty else { return 0 }
    var score = links[tag]?.contains(word.tag) == true ? 4 : 0
    if continuations[text]?.contains(word.text) == true { score += 2 }
    if tag == "at" && word.tag == "place" { score += 2 }
    if text == "在" && word.tag == "do" { score += 8 }
    if tag == "do" && word.text == "什么" { score += 5 }
    // In an action sequence, keep 先 / 给 available when the same digits
    // also spell 想订. Require an actual preceding event.
    if text == "先", word.text == "给", before?.tag == "work" || before?.tag == "arrive" {
      score += 12
    }
    // Context across a day or time expression is more informative than raw digit frequency.
    if before?.tag == "condition" && tag == "day" && word.tag == "weather" { score += 5 }
    if before?.tag == "at" && tag == "place" && word.tag == "meet" { score += 3 }
    if before?.tag == "day" && tag == "period" && word.tag == "clock" {
      if text == "早上" && ["六", "七", "八", "九"].contains(String(word.text.prefix(1))) { score += 2 }
    }
    if ["晚", "早", "推迟", "提前", "晚到", "延后"].contains(text) && word.tag == "duration" { score += 5 }
    if text == "会" && ["period", "state", "adverb"].contains(word.tag)
      && ["work", "arrive"].contains(before?.tag ?? "")
    {
      score += 5
    }
    if text == "会" && word.text == "晚一点" && ["下班", "回家", "到家", "到达"].contains(before?.text ?? "") {
      score += 2
    }
    if tag == "who" && ["等会", "等会儿"].contains(word.text) { score += 3 }
    if tag == "object" && word.text == "定好" { score += 3 }
    if tag == "clock" && word.text == "起床" {
      if ["六", "七", "八"].contains(String(text.prefix(1))) { score += 4 }
    }
    if tag == "day" && word.text == "要" { score += 2 }
    if ["是不是", "能不能", "到底"].contains(text) && word.tag == "need" { score += 4 }
    if ["了", "后", "以后", "我们"].contains(text) && word.tag == "want" { score += 3 }
    if tag == "object" && ["改到", "改成", "推迟", "取消"].contains(word.text) { score += 4 }
    if tag == "near" && word.tag == "meet" { score += 3 }
    if ["一会儿", "马上"].contains(text) && word.text == "就" { score += 3 }
    return score
  }
}

struct WordSwitch: Identifiable, Equatable {
  let part: SentencePart
  let choices: [Conversation.Word]
  var id: Int { part.id }

  // The compact strip has one button per ambiguity. Repeated taps must reach
  // every reading even if there are more than two (吃晚饭 / 吃完饭 / 吃早饭).
  var next: Conversation.Word? {
    let sorted = choices.sorted { $0.text < $1.text }
    return sorted.first { $0.text > part.text } ?? sorted.first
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
  /// Split near the visual midpoint without separating a word across rows.
  var twoLines: String {
    guard parts.count > 1 else { return text }
    let value = text
    let count = value.count
    var offset = 0
    var split = 0
    for part in parts.dropLast() {
      offset += part.text.count
      if abs(count - 2 * offset) < abs(count - 2 * split) { split = offset }
    }
    return String(value.prefix(split)) + "\n" + value.dropFirst(split)
  }
  var consumed: Int { parts.last.map { $0.id + $0.spelling.utf8.count } ?? 0 }
}

/// Each column retains a small beam of plausible endings. Appending a key only builds
/// one new column; an edit invalidates the suffix starting at the first changed key.
struct SentenceDecoder {
  private struct State {
    let score: Int
    let previous: Int
    let word: Conversation.Word
    var bonus: Conversation.PhraseBonus?
  }
  private var columns = [[State]]()
  private var keys = [UInt8]()
  private var prior = ""
  private var locks = [Int: Conversation.Word]()
  private var numeric = false
  let compact: Bool
  init(compact: Bool = false) { self.compact = compact }

  // Visit the actual predecessor chain of this hypothesis. The same final
  // syllables may follow different times, places, or actions in other paths.
  private func cueScore(_ cues: Conversation.Cues, endingAt start: Int, state: State) -> Int {
    var position = start
    var current: State? = state
    return cues.score {
      guard let step = current else { return nil }
      if position == 0 {
        current = nil
      } else {
        position -= step.word.spelling.utf8.count
        current = columns[position][step.previous]
      }
      return step.word
    }
  }

  mutating func paths(
    input: String, context: String, model: Conversation, dictionary: Pinyin, index: KeypadIndex,
    pinned: [Int: Conversation.Word] = [:]
  ) -> [SentencePath] {
    guard !input.isEmpty, input.utf8.count <= Pinyin.maxInput, !model.readings.isEmpty else {
      self = Self(compact: compact)
      return []
    }
    let chars = Array(input.utf8)
    let numberMode = input.contains(where: \.isNumber)
    let initial = model.previousWord(context)
    if columns.isEmpty || numeric != numberMode || prior != initial {
      keys = []
      let word = Conversation.Word(text: initial, spelling: "", tag: model.classes[initial] ?? "")
      columns = [
        [
          State(
            score: 0, previous: 0, word: word,
            bonus: compact ? model.phraseBonus(after: word, before: nil) : nil)
        ]
      ]
      prior = initial
      numeric = numberMode
    }
    var shared = zip(keys, chars).prefix { $0 == $1 }.count
    if locks != pinned {
      for start in Set(locks.keys).union(pinned.keys) where locks[start] != pinned[start] {
        shared = min(start, shared)
      }
      locks = pinned
    }
    columns.removeLast(columns.count - shared - 1)
    keys = chars
    let codes = numberMode ? Array(KeypadIndex.code(input).utf8) : chars
    for position in shared..<keys.count {
      let end = position + 1
      var best = [State]()
      for start in max(0, end - 20)..<end where !columns[start].isEmpty {
        guard
          !locks.contains(where: { pos, word in
            let stop = pos + word.spelling.utf8.count
            return start < stop && end > pos && (start != pos || end != stop)
          })
        else { continue }
        let key = String(decoding: codes[start..<end], as: UTF8.self)
        let mask = numberMode ? String(decoding: chars[start..<end], as: UTF8.self) : key
        var words =
          numberMode
          ? (model.digits[key] ?? []).filter { NineKey.matches($0.spelling, mask: mask) }
          : model.readings[key] ?? []
        if let fixed = locks[start] { words = [fixed] }
        if compact && words.isEmpty { continue }
        if words.isEmpty {
          let reading =
            numberMode
            ? index.words("p" + key).first(where: { NineKey.matches($0, mask: mask) }) : key
          if let reading, let text = dictionary.direct(reading, limit: 1).first {
            words = [.init(text: text, spelling: reading, tag: "")]
          } else if end - start >= 7 {
            words = model.extended.matches(mask, limit: 3).filter { $0.text.count >= 3 }
          }
        }
        for (rank, word) in words.prefix(compact ? 28 : 16).enumerated() {
          let cost =
            compact
            ? model.compactCost(word, atStart: start == 0, rank: rank)
            : word.tag.isEmpty ? 13 + word.text.count : 7 + min(3, rank)
          // Preserve a second predecessor. Two readings can merge at the same final word.
          let cues = model.cues[word.text]
          var first: State?
          var second: State?
          for (slot, item) in columns[start].enumerated() {
            let prev = start - item.word.spelling.utf8.count
            let before = start > 0 ? columns[prev][item.previous].word : nil
            let score =
              item.score - cost + (cues.map { cueScore($0, endingAt: start, state: item) } ?? 0)
              + model.transition(from: item.word.text, tag: item.word.tag, to: word, before: before)
            let adjusted =
              compact
              ? score + model.compactBonus(from: item.word, to: word, before: before)
                + (item.bonus?(word) ?? 0) : score
            let option = State(score: adjusted, previous: slot, word: word)
            if adjusted > (first?.score ?? Int.min) {
              second = first
              first = option
            } else if adjusted > (second?.score ?? Int.min) {
              second = option
            }
          }
          if let first { best.append(first) }
          if let second { best.append(second) }
        }
      }
      best.sort { $0.score > $1.score }
      var endings = [Conversation.Word: Int]()
      var kept = [State]()
      for option in best {
        guard endings[option.word, default: 0] < 2 else { continue }
        var retained = option
        if compact {
          let start = end - option.word.spelling.utf8.count
          let before = columns[start][option.previous].word
          retained.bonus = model.phraseBonus(after: option.word, before: before)
        }
        kept.append(retained)
        endings[option.word, default: 0] += 1
        if kept.count == (compact ? 18 : 10) { break }
      }
      columns.append(kept)
    }
    var results = [SentencePath]()
    var seen = Set<String>()
    // Keep the last complete stretch selectable while the user is spelling the next syllable.
    var boundary = chars.count
    while columns[boundary].isEmpty && boundary > 0 && chars.count - boundary < 6 { boundary -= 1 }
    if compact && boundary != chars.count { return [] }
    guard boundary > 0, boundary == chars.count || boundary >= 10 else { return [] }
    let final = columns[boundary]
    func endScore(_ state: State) -> Int {
      state.score + (compact ? model.compactEnding(state.word) : 0)
        + (["吗", "吧", "呢"].contains(state.word.text) && state.word.spelling.utf8.count < chars.count
          ? 5 : 0)
    }
    let ordered = final.indices.sorted { endScore(final[$0]) > endScore(final[$1]) }
    guard let top = ordered.first else { return [] }
    for i in ordered {
      guard endScore(final[top]) - endScore(final[i]) <= (compact ? 16 : 6) else { break }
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
      guard
        compact || !locks.isEmpty || known >= 2
          || (parts.count == 1 && !initial.isEmpty && known == 1)
      else { continue }
      let path = SentencePath(parts: parts.reversed())
      if compact, path.text.count < 4 { continue }
      if seen.insert(path.text).inserted { results.append(path) }
      if results.count == (compact ? 8 : 3) { break }
    }
    return results
  }
}
