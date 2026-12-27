import Foundation
import NaturalLanguage
import SQLite3

private struct Entry {
  let word, gloss, sound: String
}

/// One local connection per process. No database reads on the keyboard's main actor.
private final class Lexicon {
  private let db: OpaquePointer
  private let query: OpaquePointer

  init?(url: URL?) {
    guard let url else { return nil }
    var connection: OpaquePointer?
    guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
      let connection
    else {
      sqlite3_close(connection)
      return nil
    }
    var statement: OpaquePointer?
    guard
      sqlite3_prepare_v2(
        connection, "SELECT gloss, sound FROM words WHERE term = ?", -1, &statement, nil)
        == SQLITE_OK,
      let statement
    else {
      sqlite3_close(connection)
      return nil
    }
    db = connection
    query = statement
  }

  deinit {
    sqlite3_finalize(query)
    sqlite3_close(db)
  }

  func completions(_ prefix: String) -> [String] {
    var statement: OpaquePointer?
    // Both bounds use the primary-key index. Limit the range before sorting.
    let sql = "SELECT term FROM words WHERE term > ?1 AND term < ?1 || '{' LIMIT 48"
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
      return []
    }
    defer { sqlite3_finalize(statement) }
    return prefix.withCString { buffer in
      guard sqlite3_bind_text(statement, 1, buffer, -1, nil) == SQLITE_OK else { return [] }
      defer { sqlite3_clear_bindings(statement) }
      var words = [String]()
      while !Task.isCancelled && sqlite3_step(statement) == SQLITE_ROW {
        let word = String(cString: sqlite3_column_text(statement, 0))
        if word.allSatisfy({ $0.isASCII && $0.isLetter }) { words.append(word) }
      }
      return words.sorted { $0.count < $1.count }
    }
  }

  func lookup(_ word: String) -> Entry? {
    let key = word.lowercased()
    return key.withCString { buffer in
      defer {
        sqlite3_reset(query)
        sqlite3_clear_bindings(query)
      }
      guard sqlite3_bind_text(query, 1, buffer, -1, nil) == SQLITE_OK,
        sqlite3_step(query) == SQLITE_ROW
      else { return nil }
      return Entry(
        word: word, gloss: String(cString: sqlite3_column_text(query, 0)),
        sound: String(cString: sqlite3_column_text(query, 1)))
    }
  }
}

actor LearningEngine {
  static let shared = LearningEngine()
  private let lexicon: Lexicon?
  private static let skip: Set<String> = [
    "the", "but", "this", "just", "that", "would", "could", "there", "you", "and", "are", "was",
    "have", "has", "our", "their", "for", "not", "can", "with", "will", "from", "your", "what",
    "when", "them", "want", "going", "they", "about", "these", "我们", "他们", "你们", "这个", "那个", "一个",
    "想要", "可以", "就是", "还是", "一下", "所以", "已经", "一起", "时候", "怎么", "然后", "或者", "但是", "因为", "如果", "再说",
  ]
  init(url: URL? = Bundle.main.url(forResource: "Words", withExtension: "sqlite")) {
    lexicon = Lexicon(url: url)
  }

  func completions(for input: String) -> [String] {
    guard (2...28).contains(input.count), input.allSatisfy({ $0.isASCII && $0.isLetter }) else {
      return []
    }
    let prefix = input.lowercased()
    let frequent = [
      "hello", "help", "thanks", "thank", "please", "sorry", "tomorrow", "tonight", "today",
      "morning", "afternoon", "evening", "after", "meeting", "message", "minute", "minutes",
      "really", "ready", "right", "remember", "sounds", "works", "great", "good", "going", "want",
      "would", "could", "should", "there", "their", "the", "because", "where", "when", "what",
      "which", "your", "with", "will", "welcome", "weekend", "happy", "birthday", "beautiful",
      "restaurant", "coffee", "museum", "interesting", "important", "looking", "forward",
      "appreciate", "understand", "umbrella",
    ]
    var seen = Set([prefix])
    let matches = frequent.filter { $0.hasPrefix(prefix) } + (lexicon?.completions(prefix) ?? [])
    return matches.filter { seen.insert($0).inserted }.prefix(4).map { word in
      input == input.uppercased() ? word.uppercased() : input + word.dropFirst(input.count)
    }
  }

  /// Find vocabulary actually present in the input. Never concatenate glosses into a sentence.
  func local(_ input: LearningRequest, deferVocabulary: Bool = false) async -> [Lesson] {
    guard !Task.isCancelled, !input.text.isEmpty, input.text.count <= 300,
      input.target != input.source
    else { return [] }
    let request: LearningRequest
    if input.source == .zh, input.target == .en {
      guard !LearningRequest.containsSensitiveTerm(input.text),
        !input.text.contains("@"), !input.text.contains("://")
      else { return [] }
      request = input.lastSentence
    } else {
      request = input
    }
    let text = request.text
    if let expression = EnglishPattern.match(request),
      let span = FocusText(expression.sentence, language: .en).firstSpan(for: expression.focus),
      let lesson = build(
        request, translation: expression.sentence, kind: .pattern, focus: span,
        meaning: expression.meaning, tip: expression.tip)
    {
      return [lesson]
    }
    if request.source == .zh, request.target == .en,
      let fragment = [
        "我想": "I want…", "我想去": "I want to go to…", "我在": "I’m at…",
        "我已经": "I’ve already…", "我们明天": "Tomorrow, we…", "你现在": "Right now, you…",
        "我需要": "I need…", "我正在": "I’m currently…", "能不能": "Could you…",
        "明天上午": "tomorrow morning", "明天下午": "tomorrow afternoon", "今天晚上": "tonight",
        "你现在有空吗": "Are you free now?", "明天上午九点": "at nine tomorrow morning",
      ][text]
    {
      return make(request, translation: fragment, kind: .pattern)
    }
    if let pattern = EverydaySentence.match(request) {
      return make(request, translation: pattern.sentence, kind: .pattern, preferred: pattern.focus)
    }
    if let fragment = EverydaySentence.timeFragment(request) {
      let part = PersonalLesson(
        original: fragment.term, translated: fragment.english,
        focus: fragment.english, meaning: fragment.term, reading: englishReading(fragment.english),
        kind: .word)
      return [Lesson(personal: part, from: .zh, to: .en)]
    }
    // A complete, reviewed action is already useful when it is committed.
    // Debounce ordinary dictionary lookups, including unfinished actions.
    let cleaned = text.trimmingCharacters(in: .punctuationCharacters)
    let ready =
      request.source == .zh && request.target == .en
      && FollowUp.expressions.keys.contains(where: cleaned.hasSuffix)
    if deferVocabulary && !ready {
      do { try await Task.sleep(for: .milliseconds(350)) } catch { return [] }
    }
    guard !Task.isCancelled, request.target == request.source.other else { return [] }
    if request.source == .zh {
      return chineseVocabulary(in: cleaned)
    }
    guard let lexicon else { return [] }
    let entries: [Entry]
    if let exact = lexicon.lookup(cleaned), valid(exact, from: request.source) {
      entries = [exact]
    } else {
      entries = text.split { !$0.isLetter }.compactMap {
        let key = String($0).lowercased()
        guard key.count > 2, !Self.skip.contains(key) else { return nil }
        guard let match = lexicon.lookup(key), valid(match, from: .en) else { return nil }
        return match
      }
    }
    var seen = Set<String>()
    return entries.reversed().filter { seen.insert($0.word).inserted }.prefix(6).map { item in
      let reading = pinyin(item.gloss)
      let pair = PersonalLesson(
        original: item.word, translated: item.gloss, focus: item.gloss,
        meaning: nil, reading: reading, kind: .word)
      return Lesson(personal: pair, from: request.source, to: request.target)
    }
  }

  // Match reviewed expressions first so 电话 cannot hide 回电话. The
  // dictionary can then fill the gaps without crossing a protected span.
  private func chineseVocabulary(in text: String) -> [Lesson] {
    let chars = Array(text)
    var occupied = Set<Int>()
    var hits = [(end: Int, item: PersonalLesson)]()
    var seen = Set<String>()
    func add(
      _ term: String, _ gloss: String, _ reading: @autoclosure () -> String?, endingAt end: Int
    ) {
      guard seen.insert(term).inserted else { return }
      hits.append(
        (
          end,
          PersonalLesson(
            original: term, translated: gloss, focus: gloss,
            meaning: nil, reading: reading(), kind: .word)
        ))
    }

    var end = chars.count
    while end >= 2 && !Task.isCancelled {
      let length = min(end, FollowUp.longestExpression)
      var start = end - 1
      for i in (end - length)...(end - 2) {
        let term = String(chars[i..<end])
        guard let phrase = FollowUp.expressions[term] else { continue }
        occupied.formUnion(i..<end)
        add(term, phrase, englishReading(phrase), endingAt: end)
        start = i
        break
      }
      end = start
    }

    if let lexicon {
      if hits.isEmpty, let exact = lexicon.lookup(text), valid(exact, from: .zh) {
        add(text, exact.gloss, ipa(exact.sound), endingAt: chars.count)
      } else {
        end = chars.count
        var remaining = 6
        while end >= 2 && remaining > 0 && !Task.isCancelled {
          let last = end
          end -= 1
          guard !occupied.contains(end), MixedInput.isHan(chars[end]) else { continue }
          var lower = end
          while lower > max(0, last - 6), !occupied.contains(lower - 1),
            MixedInput.isHan(chars[lower - 1])
          { lower -= 1 }
          guard last - lower >= 2 else { continue }
          for i in lower...(last - 2) {
            let term = String(chars[i..<last])
            guard !Self.skip.contains(term), term != "我想",
              let entry = lexicon.lookup(term), valid(entry, from: .zh), !entry.sound.isEmpty
            else { continue }
            if !seen.contains(term) {
              add(term, entry.gloss, ipa(entry.sound), endingAt: last)
              remaining -= 1
            }
            end = i
            break
          }
        }
      }
    }
    guard !Task.isCancelled else { return [] }
    var translations = Set<String>()
    return hits.sorted { $0.end > $1.end }
      .filter { translations.insert($0.item.translated).inserted }.prefix(6).map {
        Lesson(personal: $0.item, from: .zh, to: .en)
      }
  }

  func make(
    _ request: LearningRequest, translation: String, kind: PersonalLesson.Kind,
    preferred: String? = nil
  ) -> [Lesson] {
    let phrase = translation.trimmingCharacters(in: .whitespacesAndNewlines)
    guard request.source != request.target, (1...300).contains(request.text.count),
      (1...1200).contains(phrase.count),
      phrase != request.text
    else { return [] }
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = phrase
    tokenizer.setLanguage(NLLanguage(rawValue: request.target.id))
    var words: [String] = []
    tokenizer.enumerateTokens(in: phrase.startIndex..<phrase.endIndex) { range, _ in
      let word = String(phrase[range])
      if word.contains(where: \.isLetter) { words.append(word) }
      return words.count < 60
    }
    let useful = words.filter {
      !Self.skip.contains($0.lowercased()) && $0.count > (request.target == .en ? 2 : 1)
    }
    var focuses = preferred.map { [$0] } ?? []
    focuses += (useful.isEmpty ? words : useful).sorted { $0.count > $1.count }
    let sentence = FocusText(phrase, language: request.target)
    var seen = Set<String>()
    var spans = [FocusSpan]()
    for word in focuses where seen.insert(word.lowercased()).inserted {
      if let span = sentence.firstSpan(for: word) { spans.append(span) }
      if spans.count == 5 { break }
    }
    // The system tokenizer may split a contraction or hyphenated word into non-selectable parts.
    if spans.isEmpty,
      let fallback = sentence.tokens.first(where: { $0.text.contains(where: \.isLetter) })
    {
      spans.append(fallback.span)
    }
    return spans.compactMap { build(request, translation: phrase, kind: kind, focus: $0) }
  }

  func refocus(
    _ item: Lesson, from source: Language, to target: Language,
    selection: FocusSpan
  ) -> Lesson? {
    let translation = item.text(target)
    guard item.personal?.kind != .word, source != target,
      FocusText(translation, language: target).contains(selection)
    else { return nil }
    if item.span(in: target) == selection { return item }
    if item.personal?.kind == .selection,
      let original = Lesson.find(item.text(source), from: source).first(where: {
        $0.text(target) == translation && $0.span(in: target) == selection
      })
    {
      return original
    }
    let request = LearningRequest(item.text(source), from: source, to: target)
    return build(
      request, translation: translation, kind: item.personal?.kind ?? .selection,
      focus: selection)
  }

  private func build(
    _ request: LearningRequest, translation: String, kind: PersonalLesson.Kind,
    focus: FocusSpan, meaning: String? = nil, tip: String? = nil
  ) -> Lesson? {
    let entry = (request.target == .en || request.target == .zh) ? lexicon?.lookup(focus.text) : nil
    let reading: String?
    switch request.target {
    case .zh: reading = pinyin(translation)
    case .en: reading = englishReading(focus.text)
    case .ko: reading = translation.applyingTransform(.toLatin, reverse: false)
    case .ja: reading = nil
    }
    let pair = PersonalLesson(
      original: request.text, translated: translation, focus: focus.text,
      meaning: meaning ?? entry?.gloss, reading: reading, kind: kind, focusOffset: focus.start,
      usageTip: tip)
    guard pair.valid else { return nil }
    return Lesson(personal: pair, from: request.source, to: request.target)
  }

  private func englishReading(_ text: String) -> String? {
    let tokens = FocusText(text, language: .en).tokens
    guard (1...12).contains(tokens.count) else { return nil }
    var sounds = [String]()
    for token in tokens {
      let word = token.text.lowercased()
      let pronunciation =
        ["i": "aɪ", "a": "ə", "are": "ɑɹ", "won’t": "woʊnt", "won't": "woʊnt"][word]
        ?? lexicon?.lookup(word)?.sound
      guard let pronunciation, !pronunciation.isEmpty else { return nil }
      sounds.append(pronunciation)
    }
    return ipa(sounds.joined(separator: " "))
  }

  private func valid(_ entry: Entry, from source: Language) -> Bool {
    let english = entry.word.allSatisfy { $0.isASCII && $0.isLetter }
    return source == .en ? english : !english
  }

  private func ipa(_ sound: String?) -> String? {
    guard let sound, !sound.isEmpty else { return nil }
    return "/\(sound)/"
  }

  private func pinyin(_ phrase: String) -> String? {
    phrase.applyingTransform(.mandarinToLatin, reverse: false)
  }
}
