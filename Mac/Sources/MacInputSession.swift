import Foundation

/// A value passed directly to the composition engine. This layer has no
/// access to native events, applications, input sources, or windows.
struct InputKey {
  enum Modifier { case command, option, control, shift, capsLock }
  let code: UInt16
  let text: String
  let unmodified: String
  let modifiers: Set<Modifier>
  let repeated: Bool
}

@MainActor
protocol TextTarget: AnyObject {
  var identifier: String { get }
  var selection: NSRange { get }
  var secure: Bool { get }
  var caret: NSRect { get }
  var windowLevel: Int { get }
  func insert(_ text: String)
}

enum InputDisplay {
  case choices(String, [String], Int, continuation: String?)
  case practice(Practice)
  case lesson(Lesson, saved: Bool)
  case status(String)
}

@MainActor
protocol InputOutput: AnyObject {
  @discardableResult func show(_ content: InputDisplay, at caret: NSRect, level: Int) -> Bool
  func hide()
  func speak(_ english: String)
  func stop()
}

@MainActor
final class MacInputSession {
  private let typing: InputSession
  private let output: InputOutput
  private let store: StudyStore
  private let resolve: @MainActor (LearningRequest) async -> Lesson?
  private var lookup: Task<Void, Never>?
  private var expiry: Task<Void, Never>?
  private var generation = 0
  private var current: Lesson?
  private var practice: Practice?
  private struct Continuation {
    let text: String
    let prefix: String
    let revision: Int
  }
  private var continuation: Continuation?
  private var clientID = ""
  private var expected: NSRange?
  private var page = 0
  private var english = false
  private var uppercaseWord = false
  private var writing = false
  private static let pageSize = 5

  init(
    output: InputOutput, store: StudyStore, typing: InputSession = InputSession(),
    resolve: @escaping @MainActor (LearningRequest) async -> Lesson? = {
      await LearningEngine.shared.local($0, deferVocabulary: true).first
    }
  ) {
    self.typing = typing
    self.output = output
    self.store = store
    self.resolve = resolve
  }

  private func dismiss(hide: Bool = true) {
    generation &+= 1
    lookup?.cancel()
    lookup = nil
    expiry?.cancel()
    expiry = nil
    current = nil
    continuation = nil
    practice = nil
    output.stop()
    if hide { output.hide() }
  }

  func reset() {
    dismiss()
    page = 0
    uppercaseWord = false
    expected = nil
    clientID = ""
    typing.clear()
  }

  private func valid(_ target: TextTarget) -> Bool {
    !target.secure && !clientID.isEmpty && target.identifier == clientID
      && expected == target.selection
  }

  @discardableResult private func present(
    _ value: InputDisplay, in target: TextTarget, temporary: Bool = false
  ) -> Bool {
    let caret = target.caret
    guard caret.size.height > 0, output.show(value, at: caret, level: target.windowLevel) else {
      dismiss()
      return false
    }
    if temporary {
      expiry?.cancel()
      let ticket = generation
      let timeout: Duration = practice == nil ? .seconds(8) : .seconds(30)
      expiry = Task { [weak self] in
        do { try await Task.sleep(for: timeout) } catch { return }
        guard let self, generation == ticket else { return }
        dismiss()
      }
    }
    return true
  }

  private var visible: ArraySlice<Candidate> {
    typing.choices.dropFirst(page * Self.pageSize).prefix(Self.pageSize)
  }

  @discardableResult private func renderDraft(_ target: TextTarget) -> Bool {
    continuation = nil
    guard !typing.pinyin.isEmpty else {
      output.hide()
      return true
    }
    if page == 0, let phrase = typing.keyedPrediction {
      continuation = Continuation(text: phrase, prefix: typing.recent, revision: typing.revision)
    }
    return present(
      .choices(
        typing.compositionLabel, visible.map(\.text), page, continuation: continuation?.text),
      in: target)
  }

  private enum Selection {
    case candidate(Candidate)
    case completion(Continuation)
    case literal
  }

  /// Only completed selections go to the client. No marked text is left
  /// behind if the user cancels, switches fields, or opens another app.
  private func commit(
    _ selection: Selection, to target: TextTarget, learn: Bool = true,
    space: Bool = false
  ) {
    guard !typing.pinyin.isEmpty, valid(target), !writing else { return }
    dismiss()
    page = 0
    var text = ""
    typing.insert = { text += $0 }
    defer { typing.insert = { _ in } }
    switch selection {
    case .candidate(let choice):
      typing.select(choice)
    case .completion(let hint):
      // This adapter never reads surrounding text. Require continuity of
      // the same client and caret since our last verified insertion.
      typing.matchesHost = { [weak self] prefix in
        prefix == hint.prefix && self?.valid(target) == true
      }
      typing.acceptKeyedPrediction(hint.text, at: hint.revision)
      typing.matchesHost = { _ in false }
    case .literal:
      text = typing.pinyin
      typing.cancelComposition()
    }
    guard !text.isEmpty else { return }
    let latin = text.allSatisfy { $0.isASCII }
    if latin && space && typing.pinyin.isEmpty { text += " " }
    let ticket = generation
    writing = true
    target.insert(text)
    writing = false
    // A host may synchronously change focus during insertion.
    guard ticket == generation else { return }
    guard !target.secure, target.identifier == clientID else {
      reset()
      return
    }
    let selection = target.selection
    guard let before = expected, before.location <= Int.max - text.utf16.count,
      selection.location == before.location + text.utf16.count, selection.length == 0
    else {
      reset()
      return
    }
    expected = selection
    if !typing.pinyin.isEmpty {
      if !renderDraft(target) { recover(typing.pinyin, in: target) }
      return
    }
    guard learn, !latin else {
      reset()
      return
    }
    // Keep the suppression context across adjacent selections, including
    // a sensitive prefix. Only a real input boundary resets it.
    guard let request = typing.localRequest(at: typing.revision, from: .zh, to: .en)
    else { return }
    let curated = typing.suggestions(from: .zh).first
    let resolve = self.resolve
    lookup = Task { [weak self] in
      let item: Lesson?
      if let curated { item = curated } else { item = await resolve(request) }
      guard !Task.isCancelled, let self, generation == ticket else { return }
      lookup = nil
      guard let item, valid(target) else { return }
      current = item
      present(.lesson(item, saved: store.saved(item)), in: target, temporary: true)
    }
  }

  private func recover(_ previous: String, in target: TextTarget) {
    let safe = !previous.isEmpty && valid(target)
    reset()
    if safe {
      writing = true
      target.insert(previous)
      writing = false
    }
  }

  func finishLiteral(target: TextTarget) {
    guard !writing, !typing.pinyin.isEmpty else { return }
    commit(.literal, to: target, learn: false)
    reset()
  }

  private func shortcut(_ key: String, target: TextTarget) -> Bool {
    if key == "e" && typing.pinyin.isEmpty {
      english.toggle()
      dismiss()
      typing.clear()
      present(.status(english ? "英文直通 · ⌃⇧E 切回拼音" : "言外拼音"), in: target, temporary: true)
      return true
    }
    if key == "r" && !english && typing.pinyin.isEmpty && !typing.disabled && !store.cards.isEmpty {
      guard target.caret.size.height > 0,
        typing.recent.isEmpty || typing.localRequest(at: typing.revision, from: .zh, to: .en) != nil
      else { return false }
      let previous = practice
      dismiss()
      if var previous {
        guard previous.advance() else {
          present(.status("本轮结束 · 继续打字即可"), in: target, temporary: true)
          return true
        }
        practice = previous
      } else {
        practice = Practice(store.cards)
      }
      if let practice {
        present(.practice(practice), in: target, temporary: true)
      } else {
        present(.status("暂无收藏 · 在学习卡上按 ⌃⇧S 收藏"), in: target, temporary: true)
      }
      return true
    }
    if let practice, key == "l" {
      output.speak(practice.quiz.lesson.text(.en))
      return true
    }
    guard let item = current else { return false }
    switch key {
    case "l": output.speak(item.text(.en))
    case "s":
      // Repeated key events must never remove an existing favorite.
      if !store.saved(item) { store.toggle(item) }
      present(.lesson(item, saved: store.saved(item)), in: target, temporary: true)
    default: return false
    }
    return true
  }

  func handle(_ event: InputKey, target: TextTarget) -> Bool {
    guard !writing else { return false }
    guard !target.secure else {
      reset()
      return false
    }
    let flags = event.modifiers
    let key = event.unmodified.lowercased()
    let isShortcut =
      flags == [.control, .shift] && !event.repeated
      && ["e", "r", "s", "l"].contains(key)
    // Application shortcuts and English passthrough do not need a round
    // trip to the host for the document identifier or selection.
    if !isShortcut
      && (english || !flags.isDisjoint(with: [.command, .option, .control, .capsLock]))
    {
      reset()
      return false
    }
    let id = target.identifier
    let selection = target.selection
    guard !id.isEmpty, selection.location != NSNotFound, selection.length != NSNotFound else {
      reset()
      return false
    }
    if clientID != id || expected != selection {
      reset()
      clientID = id
      expected = selection
    }
    if isShortcut {
      if shortcut(key, target: target) { return true }
      reset()
      return false
    }
    if event.code == 53 && flags.isEmpty {
      let handled = !typing.pinyin.isEmpty || current != nil || lookup != nil || expiry != nil
      reset()
      return handled
    }

    if var round = practice, flags.isEmpty, let number = Int(key),
      (1...round.quiz.options.count).contains(number)
    {
      if event.repeated { return true }
      if round.answered {
        reset()
        return false
      }
      round.choose(number, store: store)
      practice = round
      present(.practice(round), in: target, temporary: true)
      return true
    }

    let letter = key.utf8.count == 1 && key.utf8.allSatisfy { (97...122).contains($0) }
    if letter && (uppercaseWord || flags == [.shift]) {
      if !typing.pinyin.isEmpty { finishLiteral(target: target) } else { reset() }
      // Let an initial capital start an ordinary Latin word. Rebase on
      // the next key because the host, not this session, inserts it.
      uppercaseWord = true
      clientID = id
      if selection.location < Int.max {
        expected = NSRange(location: selection.location + 1, length: 0)
      }
      return false
    }
    uppercaseWord = false
    if letter && flags.isEmpty {
      // Keep the last visible spelling. If presentation fails, return the
      // current keystroke to the host and settle only the previous draft.
      let previous = typing.pinyin
      guard previous.count < Pinyin.maxInput else {
        finishLiteral(target: target)
        return false
      }
      dismiss(hide: previous.isEmpty)
      page = 0
      typing.type(key, composing: true)
      guard renderDraft(target) else {
        recover(previous, in: target)
        return false
      }
      return true
    }

    guard !typing.pinyin.isEmpty else {
      reset()
      return false
    }
    if flags.isEmpty {
      switch event.code {
      case 36, 76: finishLiteral(target: target)
      case 48:
        guard let hint = continuation else { return passThrough(event, target: target) }
        commit(.completion(hint), to: target)
      case 49:
        commit(visible.first.map(Selection.candidate) ?? .literal, to: target, space: true)
      case 51:
        typing.backspace()
        page = 0
        if !renderDraft(target) { recover(typing.pinyin, in: target) }
      case 123, 124:
        typing.moveInComposition(by: event.code == 123 ? -1 : 1)
        if !renderDraft(target) { recover(typing.pinyin, in: target) }
      case 125, 126:
        let last = max(0, typing.choices.count - 1) / Self.pageSize
        page = min(last, max(0, page + (event.code == 125 ? 1 : -1)))
        if !renderDraft(target) { recover(typing.pinyin, in: target) }
      default:
        guard let number = Int(key), (1...Self.pageSize).contains(number),
          let item = visible.dropFirst(number - 1).first
        else { return passThrough(event, target: target) }
        commit(.candidate(item), to: target)
      }
      return true
    }
    return passThrough(event, target: target)
  }

  private func passThrough(_ event: InputKey, target: TextTarget) -> Bool {
    if let char = event.text.first, char.isPunctuation,
      let top = visible.first, top.consumed == typing.pinyin.count,
      typing.hints[top]?.needsConfirmation != true
    {
      commit(.candidate(top), to: target, learn: false)
    } else {
      finishLiteral(target: target)
    }
    return false
  }
}
