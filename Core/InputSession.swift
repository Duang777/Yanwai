import Foundation
import Observation

/// The only path from a keyboard action to the host. No translation or lesson can write text.
@MainActor @Observable
final class InputSession {
  private let dictionary: () -> Pinyin
  private let defaults: UserDefaults
  private(set) var revision = 0
  private(set) var recent = ""
  private(set) var pinyin = ""
  private(set) var choices: [Candidate] = []
  private(set) var restricted = false
  var paused: Bool {
    didSet {
      defaults.set(paused, forKey: "paused")
      recent = ""
      revision += 1
    }
  }
  var disabled: Bool { paused || restricted }
  var insert: (String) -> Void = { _ in }
  var delete: () -> Void = {}
  var advance: (() -> Void)?

  init(defaults: UserDefaults = .standard, dictionary: @escaping () -> Pinyin = { .bundled }) {
    self.defaults = defaults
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
      compose(pinyin + character)
    } else {
      // A punctuation key commits the whole composition, never just the first prefix.
      let prefix = choices.first.flatMap { $0.consumed == pinyin.count ? $0.text : nil } ?? pinyin
      compose("")
      commit(prefix + character)
    }
  }

  func select(_ choice: Candidate) {
    guard choices.contains(choice) else { return }
    compose(String(pinyin.dropFirst(choice.consumed)))
    commit(choice.text)
  }

  func space() {
    if let first = choices.first {
      select(first)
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
      compose(String(pinyin.dropLast()))
      return
    }
    if !recent.isEmpty { recent.removeLast() }
    revision += 1
    delete()
  }

  func clear(restricted: Bool? = nil) {
    if let restricted { self.restricted = restricted }
    recent = ""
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

  private func compose(_ newValue: String) {
    guard pinyin != newValue else { return }
    pinyin = newValue
    choices = pinyin.isEmpty ? [] : dictionary().candidates(pinyin)
    revision += 1
  }

  private func commit(_ text: String) {
    if !disabled {
      recent = text.contains("\n") ? "" : String((recent + text).suffix(80))
    }
    revision += 1
    insert(text)
  }
}
