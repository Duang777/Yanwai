import Foundation
import Observation

/// The only path to the host. Model completion alone never inserts or deletes text.
@MainActor @Observable
final class InputSession {
  private let dictionary: () -> Pinyin
  private let defaults: UserDefaults
  private(set) var revision = 0
  private(set) var recent = ""
  private(set) var pinyin = ""
  private let shortcutsDictionary: Pinyin?
  private var memory: CandidateMemory
  private var suggestions = PinyinSuggestions()
  var choices: [Candidate] { suggestions.choices }
  var hints: [Candidate: PinyinSuggestions.Hint] { suggestions.hints }
  var rememberedCount: Int { memory.count }
  private(set) var caret = 0
  var abbreviations: Bool {
    didSet {
      defaults.set(abbreviations, forKey: "abbreviations")
      refreshChoices()
    }
  }
  var fuzzy: Bool {
    didSet {
      defaults.set(fuzzy, forKey: "fuzzy")
      refreshChoices()
    }
  }
  var rememberChoices: Bool {
    didSet {
      defaults.set(rememberChoices, forKey: "rememberChoices")
      if !rememberChoices { memory.clear() }
      refreshChoices()
    }
  }
  func resetRanking() {
    memory.clear()
    refreshChoices()
  }
  func cancelComposition() { compose("") }

  func moveInComposition(by amount: Int) {
    caret = max(0, min(pinyin.count, caret + max(-48, min(48, amount))))
  }
  var compositionLabel: String {
    guard caret < pinyin.count else { return pinyin }
    return String(pinyin.prefix(caret)) + "│" + pinyin.dropFirst(caret)
  }
  private(set) var restricted = false
  var paused: Bool {
    didSet {
      defaults.set(paused, forKey: "paused")
      recent = ""
      truncated = false
      refreshChoices()
      revision += 1
    }
  }
  var disabled: Bool { paused || restricted }
  var insert: (String) -> Void = { _ in }
  var delete: () -> Void = {}
  var advance: (() -> Void)?
  var move: (Int) -> Void = { _ in }
  var matchesHost: (String) -> Bool = { _ in false }
  private(set) var shortcuts: [String]
  private(set) var truncated = false

  var completionPrefix: String? {
    guard !disabled, pinyin.isEmpty, translationInput(at: revision) != nil else { return nil }
    let prefix = String(recent.reversed().prefix { $0.isASCII && $0.isLetter }.reversed())
    guard (2...28).contains(prefix.count) else { return nil }
    return prefix
  }

  func complete(_ candidate: String, at version: Int) {
    guard revision == version, let prefix = completionPrefix,
      candidate.allSatisfy({ $0.isASCII && $0.isLetter }),
      candidate.count > prefix.count, candidate.lowercased().hasPrefix(prefix.lowercased())
    else { return }
    let tail = String(candidate.dropFirst(prefix.count))
    commit((prefix == prefix.uppercased() ? tail.uppercased() : tail) + " ")
  }

  func moveCursor(by offset: Int) {
    guard pinyin.isEmpty, offset != 0 else { return }
    clear()
    move(max(-20, min(20, offset)))
  }

  // Pinned phrases are opt-in. No automatic clipboard, frequency or keystroke log.
  func pin(_ text: String, at version: Int) {
    guard !truncated, text == translationInput(at: version), Self.isShortcut(text),
      !shortcuts.contains(text), shortcuts.count < 30
    else { return }
    shortcuts.insert(text, at: 0)
    defaults.set(shortcuts, forKey: "keyboardShortcuts")
  }

  func unpin(_ text: String) {
    shortcuts.removeAll { $0 == text }
    defaults.set(shortcuts, forKey: "keyboardShortcuts")
  }

  private static func isShortcut(_ text: String) -> Bool {
    (1...80).contains(text.count) && text.isSingleLineInput
  }

  func insertShortcut(_ text: String) {
    guard pinyin.isEmpty, text.isSingleLineInput else { return }
    commit(text)
  }

  func appendTranslation(_ text: String, for input: String, at version: Int) {
    guard !truncated, translationInput(at: version) == input, text.isSingleLineInput,
      matchesHost(recent)
    else { return }
    commit((recent.last?.isWhitespace == true ? "" : " ") + text)
    clear()
  }

  init(
    defaults: UserDefaults = .standard, shortcutsDictionary: Pinyin? = nil,
    dictionary: @escaping () -> Pinyin = { .bundled }
  ) {
    self.defaults = defaults
    self.shortcutsDictionary = shortcutsDictionary
    memory = CandidateMemory(defaults: defaults)
    abbreviations = defaults.object(forKey: "abbreviations") as? Bool ?? true
    fuzzy = defaults.bool(forKey: "fuzzy")
    rememberChoices = defaults.bool(forKey: "rememberChoices")
    shortcuts = Array(
      (defaults.stringArray(forKey: "keyboardShortcuts") ?? []).filter(Self.isShortcut).prefix(30))
    self.dictionary = dictionary
    paused = defaults.bool(forKey: "paused")
  }

  /// Preview only a complete first candidate. Never commit a preview into the host.
  func suggestions(from language: Language) -> [Lesson] {
    guard !disabled else { return [] }
    var text = recent
    if !pinyin.isEmpty {
      guard let first = choices.first, first.consumed == pinyin.count else { return [] }
      text += first.text
    }
    let fragments = text.split { "，。！？；,.!?;".contains($0) }
    guard let last = fragments.last(where: { !$0.allSatisfy(\.isWhitespace) }) else { return [] }
    return Lesson.find(String(last), from: language)
  }

  func type(_ character: String, composing: Bool) {
    if composing {
      guard pinyin.count < Pinyin.maxInput else { return }
      guard character.utf8.allSatisfy({ (97...122).contains($0) }),
        pinyin.count + character.count <= Pinyin.maxInput
      else { return }
      compose(
        String(pinyin.prefix(caret)) + character + pinyin.dropFirst(caret),
        caret: caret + character.count)
    } else {
      // A punctuation key commits the whole composition, never just the first prefix.
      let prefix =
        choices.first.flatMap {
          $0.consumed == pinyin.count && hints[$0]?.needsConfirmation != true ? $0.text : nil
        } ?? pinyin
      compose("")
      commit(prefix + character)
    }
  }

  func select(_ choice: Candidate, explicit: Bool = true) {
    guard choices.contains(choice) else { return }
    if explicit, rememberChoices, !disabled, hints[choice]?.needsConfirmation != true {
      memory.record(choice, input: pinyin, dictionary: dictionary())
    }
    compose(String(pinyin.dropFirst(choice.consumed)))
    commit(choice.text)
  }

  func space() {
    if let first = choices.first {
      select(first, explicit: false)
    } else if pinyin.isEmpty {
      commit(" ")
    } else {
      confirmLiteral()
    }
  }

  func confirmLiteral() {
    let raw = pinyin
    compose("")
    commit(raw.isEmpty ? "\n" : raw)
  }

  func backspace() {
    if !pinyin.isEmpty {
      guard caret > 0 else { return }
      compose(String(pinyin.prefix(caret - 1)) + pinyin.dropFirst(caret), caret: caret - 1)
      return
    }
    if !recent.isEmpty { recent.removeLast() }
    revision += 1
    delete()
  }

  func clear(restricted: Bool? = nil) {
    if let restricted { self.restricted = restricted }
    recent = ""
    truncated = false
    compose("")
    revision += 1
  }

  /// Invalidate a delayed result even when the user deletes and retypes identical text.
  func translationInput(at version: Int) -> String? {
    guard version == revision, !disabled, pinyin.isEmpty else { return nil }
    let input = recent.trimmingCharacters(in: .whitespacesAndNewlines)
    guard input.count > 1, !input.contains(where: { $0.isNumber }),
      !input.contains("@"), !input.contains("://")
    else { return nil }
    return input
  }

  private func compose(_ newValue: String, caret: Int? = nil) {
    guard pinyin != newValue else { return }
    pinyin = newValue
    self.caret = caret ?? newValue.count
    refreshChoices()
    revision += 1
  }

  private func refreshChoices() {
    guard !pinyin.isEmpty else {
      suggestions = PinyinSuggestions()
      return
    }
    let lexicon = dictionary()
    let preferred = rememberChoices && !disabled ? memory.preferred(for: pinyin, in: lexicon) : nil
    suggestions = PinyinSuggestions(
      input: pinyin, dictionary: lexicon,
      shortcuts: abbreviations ? (shortcutsDictionary ?? .shortcuts) : nil, fuzzy: fuzzy,
      preferred: preferred)
  }

  private func commit(_ text: String) {
    if !disabled {
      let combined = recent + text
      truncated = !text.contains("\n") && (truncated || combined.count > 80)
      recent = text.contains("\n") ? "" : String(combined.suffix(80))
    }
    revision += 1
    insert(text)
  }
}

extension String {
  var isSingleLineInput: Bool {
    !isEmpty && count <= 650 && self == trimmingCharacters(in: .whitespacesAndNewlines)
      && !unicodeScalars.contains { CharacterSet.controlCharacters.union(.newlines).contains($0) }
  }
}
