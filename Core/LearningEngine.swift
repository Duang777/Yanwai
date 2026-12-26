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
    "想要", "可以", "就是", "还是", "一下", "所以", "已经", "一起", "时候", "怎么",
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
  func local(_ request: LearningRequest) -> [Lesson] {
    let text = request.text
    guard !text.isEmpty, text.count <= 300, request.target != request.source else { return [] }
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
    guard request.target == request.source.other, let lexicon else { return [] }
    let cleaned = text.trimmingCharacters(in: .punctuationCharacters)
    var entries: [Entry] = []
    if let exact = lexicon.lookup(cleaned), valid(exact, from: request.source) {
      entries = [exact]
    } else if request.source == .zh {
      let chars = Array(cleaned)
      var start = 0
      while start + 1 < chars.count && entries.count < 10 && !Task.isCancelled {
        var length = 1
        for end in (start + 2...min(chars.count, start + 6)).reversed() {
          let candidate = String(chars[start..<end])
          guard candidate != "我想", !Self.skip.contains(candidate),
            let match = lexicon.lookup(candidate),
            valid(match, from: .zh)
          else {
            continue
          }
          length = end - start
          entries.append(match)
          break
        }
        start += length
      }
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
      let reading = request.target == .zh ? pinyin(item.gloss) : ipa(item.sound)
      let pair = PersonalLesson(
        original: item.word, translated: item.gloss, focus: item.gloss,
        meaning: nil, reading: reading, kind: .word)
      return Lesson(personal: pair, from: request.source, to: request.target)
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
    focus: FocusSpan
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
      meaning: entry?.gloss, reading: reading, kind: kind, focusOffset: focus.start)
    guard pair.valid else { return nil }
    return Lesson(personal: pair, from: request.source, to: request.target)
  }

  private func englishReading(_ text: String) -> String? {
    let tokens = FocusText(text, language: .en).tokens
    guard (1...12).contains(tokens.count) else { return nil }
    var sounds = [String]()
    for token in tokens {
      let word = token.text.lowercased()
      let pronunciation = ["i": "aɪ", "a": "ə"][word] ?? lexicon?.lookup(word)?.sound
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
