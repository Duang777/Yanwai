import AppKit
import InputMethodKit
import SwiftUI

// This executable does not create an IMKServer, activate an input source,
// post events, order a window on screen or access the system clipboard.
@MainActor
private final class Host: TextTarget {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 720, height: 240),
    styleMask: [.titled], backing: .buffered, defer: true)
  let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 720, height: 240))
  var identifier = UUID().uuidString
  var secure = false
  var caret = NSRect(x: 320, y: 440, width: 1, height: 20)
  var windowLevel = 5
  var selection: NSRange { view.selectedRange() }
  var commits = [String]()
  var reenter: (() -> Void)?

  init() {
    window.contentView = view
    view.isAutomaticQuoteSubstitutionEnabled = false
    precondition(window.makeFirstResponder(view))
  }

  func insert(_ text: String) {
    commits.append(text)
    view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    reenter?()
  }

  func send(
    _ session: MacInputSession, _ text: String, _ code: UInt16 = 0,
    _ flags: NSEvent.ModifierFlags = []
  ) -> Bool {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
      windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
      isARepeat: false,
      keyCode: code)!
    return session.handle(event, target: self)
  }
  func type(_ session: MacInputSession, _ letters: String) {
    for key in letters {
      precondition(send(session, String(key)), "Unexpected passthrough: " + letters)
    }
  }
}

@MainActor
private final class Recording: InputOutput {
  var content: InputDisplay?
  var anchor: NSRect?
  var spoken: String?
  var lesson: Lesson? {
    if case .lesson(let value, _) = content { return value }
    return nil
  }
  func show(_ value: InputDisplay, at caret: NSRect, level: Int) -> Bool {
    content = value
    anchor = caret
    return true
  }
  func hide() {
    content = nil
    anchor = nil
  }
  func speak(_ english: String) { spoken = english }
  func stop() { spoken = nil }

  func waitForLesson() async throws {
    for _ in 0..<200 {
      if lesson != nil { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    fatalError("Learning item timed out")
  }

  func render(_ name: String) throws {
    let renderer = ImageRenderer(
      content: InputCard(content: content!).environment(\.colorScheme, .light))
    renderer.scale = 2
    guard let image = renderer.cgImage,
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("Missing card image") }
    try png.write(
      to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
  }
}

@main
enum HostTests {
  @MainActor static func main() async throws {
    _ = NSApplication.shared
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
    let plist =
      try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
    let name = plist[IMKControllerClass] as! String
    precondition(NSClassFromString(name) === YanwaiInputController.self)
    precondition(
      plist["InputMethodConnectionName"] as? String == (plist["CFBundleIdentifier"] as! String)
        + "_Connection")
    precondition(Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") == nil)
    let domain = "YanwaiTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }
    let store = StudyStore(defaults: defaults)
    let output = Recording()
    let typing = InputSession(defaults: defaults)
    let session = MacInputSession(output: output, store: store, typing: typing)
    let host = Host()
    let shortcut: NSEvent.ModifierFlags = [.control, .shift]
    let full = "wokaiwanhuizaigeinihuidianhua"
    let original = "我开完会再给你回电话"
    let english = "I’ll call you back after the meeting."
    host.view.string = "🌿 这里"
    host.view.setSelectedRange(NSRange(location: 3, length: 2))
    host.type(session, full)
    precondition(host.commits.isEmpty)
    guard case .choices(let raw, let list, 0, _) = output.content, list.first == original,
      raw == full
    else { fatalError("Missing first candidate") }
    try output.render("candidates")
    host.reenter = { [weak session, weak host] in
      if let host { session?.finishLiteral(target: host) }
    }
    precondition(host.send(session, " ", 49))
    session.finishLiteral(target: host)
    precondition(host.commits == [original] && host.view.string == "🌿 " + original)
    try await output.waitForLesson()
    precondition(output.lesson?.text(.en) == english)
    host.reenter = nil

    // A second host verifies the learning path without explicit composition termination.
    let editor = Host()
    editor.type(session, full)
    precondition(editor.send(session, "1", 18))
    editor.caret.origin.x += 26
    try await output.waitForLesson()
    precondition(editor.window.firstResponder === editor.view && !editor.window.isVisible)
    precondition(editor.view.string == original && editor.commits == [original])
    precondition(output.anchor == editor.caret)
    precondition(output.lesson?.text(.en) == english)
    precondition(output.lesson?.segments(.en).1 == "call you back")
    precondition(output.lesson?.reading(.en) == "/kɔl juː bæk/")
    try output.render("lesson")
    if let screen = NSScreen.main {
      // Use the production NSHostingView and NSPanel, withholding only
      // the command to put the window on the user's screen.
      var frames = [NSRect]()
      let popup = InputPanel { panel in
        precondition(!panel.isVisible && !panel.canBecomeKey && !panel.canBecomeMain)
        precondition(panel.ignoresMouseEvents && panel.styleMask.contains(.nonactivatingPanel))
        precondition(screen.visibleFrame.contains(panel.frame))
        precondition(panel.frame.width >= 350 && panel.frame.height > 60)
        frames.append(panel.frame)
      }
      let caret = NSRect(
        x: screen.visibleFrame.midX, y: screen.visibleFrame.midY, width: 1, height: 18)
      popup.show(.choices(raw, list, 0, continuation: nil), at: caret, level: 0)
      popup.show(output.content!, at: caret, level: 0)
      precondition(frames.count == 2 && frames[0].height != frames[1].height)
      precondition(editor.window.firstResponder === editor.view)
      print(
        "PASS hidden non-activating NSPanel with production SwiftUI content", frames.map(\.size))
    } else {
      print("SKIP no NSScreen available")
    }
    precondition(defaults.data(forKey: "cards") == nil)
    precondition(editor.send(session, "l", 37, shortcut) && output.spoken == english)
    for _ in 0..<2 { precondition(editor.send(session, "s", 1, shortcut)) }
    precondition(StudyStore(defaults: defaults).cards.count == 1)
    try output.render("saved")
    precondition(editor.send(session, "", 53) && output.content == nil && output.spoken == nil)
    precondition(editor.commits == [original])
    print(
      "PASS two NSTextViews, UTF-16 replacement, first/number selection, single commit, focus, lesson, pronunciation, speech request, explicit save, escape"
    )

    // Practice stays in the panel, never in the host's text storage.
    precondition(editor.send(session, "r", 15, shortcut))
    guard case .practice(let round) = output.content else { fatalError("Missing practice") }
    precondition(round.quiz.answer == "call you back" && !round.answered)
    try output.render("question")
    let answer = round.quiz.options.firstIndex { $0.text == round.quiz.answer }! + 1
    precondition(editor.send(session, String(answer), 18))
    precondition(store.cards.first?.history?.correct == 1)
    precondition(editor.commits == [original] && editor.view.string == original)
    try output.render("answer")
    precondition(editor.send(session, "", 53))
    precondition(editor.send(session, "r", 15, shortcut))
    editor.identifier = UUID().uuidString
    precondition(!editor.send(session, "1", 18))
    precondition(output.content == nil && store.cards.first?.history?.correct == 1)

    let writing = Host()
    writing.type(session, "wokaiwanhui")
    precondition(writing.send(session, " ", 49))
    writing.type(session, "zgn")
    guard case .choices(_, let choices, 0, let completion) = output.content else {
      fatalError("No candidate")
    }
    precondition(completion == "再给你回电话" && choices.first != completion)
    try output.render("completion")
    precondition(writing.send(session, "\t", 48))
    try await output.waitForLesson()
    precondition(writing.commits == ["我开完会", "再给你回电话"])
    precondition(output.lesson?.text(.en) == english)
    precondition(!writing.send(session, "\t", 48))
    let space = Host()
    space.type(session, "wokaiwanhui")
    precondition(space.send(session, " ", 49))
    space.type(session, "zgn")
    precondition(space.send(session, " ", 49))
    precondition(space.commits.last == choices.first && space.view.string != original)
    session.reset()
    print("PASS explicit Tab vs Space, practice isolation, first outcome only, stale answers")

    for (pieces, target, translation) in [
      (["wokaiwanhui", "zaigeinihuidianhua"], original, english),
      (["wxbzgnhxx"], "我下班再给你回消息", "I’ll text you back after work."),
      (["wbhgnhdh"], "我不会给你回电话", "I won’t call you back."),
      (["wokuaidaole"], "我快到了", "I’m almost there."),
      (
        ["wochiwanfanzaigeinidadianhua"], "我吃完饭再给你打电话", "I’ll give you a call when I’m done eating."
      ),
    ] {
      let field = Host()
      for part in pieces {
        field.type(session, part)
        precondition(output.lesson == nil)
        precondition(field.send(session, " ", 49))
      }
      try await output.waitForLesson()
      precondition(
        field.view.string == target && field.commits.count == pieces.count, field.view.string)
      precondition(output.lesson?.text(.en) == translation, output.lesson?.text(.en) ?? "no lesson")
    }
    print(
      "PASS split selections, abbreviated message, negative, existing example, different event and action"
    )

    let unknown = Host()
    unknown.type(session, "wojintianbuhuigeinihuidianhua")
    precondition(unknown.send(session, " ", 49))
    try await output.waitForLesson()
    precondition(output.lesson?.personal?.kind == .word && output.lesson?.text(.en) == "call back")
    try output.render("partial")
    precondition(unknown.send(session, "a"))
    precondition(output.lesson == nil)
    precondition(unknown.send(session, "", 53))
    precondition(unknown.commits.count == 1)

    let host2 = Host()
    host2.type(session, "ni")
    precondition(host2.send(session, "", 125))
    guard case .choices(_, let page, 1, _) = output.content else { fatalError("No next page") }
    precondition(host2.send(session, "1", 18) && host2.commits == [page[0]])
    host2.type(session, "abc")
    precondition(host2.send(session, "", 51))
    precondition(host2.send(session, "\r", 36) && host2.commits.last == "ab")
    host2.type(session, "meeting")
    precondition(host2.send(session, " ", 49) && host2.commits.last == "meeting ")
    precondition(host2.send(session, "e", 14, shortcut))
    for c in "raw words" { precondition(!host2.send(session, String(c))) }
    precondition(host2.send(session, "e", 14, shortcut))
    for flags: NSEvent.ModifierFlags in [.command, .option, .control, [.command, .shift]] {
      host2.type(session, "pin")
      let count = host2.commits.count
      precondition(!host2.send(session, "c", 8, flags) && host2.commits.count == count)
    }
    precondition(!host2.send(session, "L", 37, .shift))
    precondition(!host2.send(session, "s", 1, shortcut))
    print(
      "PASS partial vocabulary, next page, backspace, raw input, English passthrough, application shortcuts"
    )

    let privateHost = Host()
    privateHost.type(session, "wokaiwanhui")
    privateHost.secure = true
    precondition(!privateHost.send(session, " ", 49))
    precondition(privateHost.commits.isEmpty && output.content == nil && typing.pinyin.isEmpty)
    privateHost.secure = false
    privateHost.type(session, "wkwhzgnhdh")
    privateHost.identifier = UUID().uuidString
    precondition(!privateHost.send(session, " ", 49) && privateHost.commits.isEmpty)
    privateHost.type(session, "wkwhzgnhdh")
    privateHost.secure = true
    session.finishLiteral(target: privateHost)
    precondition(privateHost.commits.isEmpty)
    privateHost.secure = false
    privateHost.caret = .zero
    precondition(!privateHost.send(session, "w"))
    session.reset()

    let protected = Host()
    protected.type(session, "mima")
    precondition(protected.send(session, " ", 49))
    precondition(protected.view.string == "密码", protected.view.string)
    protected.type(session, full)
    precondition(protected.send(session, " ", 49))
    precondition(typing.localRequest(at: typing.revision, from: .zh, to: .en) == nil)
    try await Task.sleep(for: .milliseconds(50))
    precondition(output.lesson == nil)
    session.reset()
    typing.paused = true
    protected.type(session, full)
    precondition(protected.send(session, " ", 49))
    precondition(protected.commits.last == original && typing.recent.isEmpty)
    typing.paused = false
    session.reset()
    print("PASS sensitive prefix across selections, learning paused")

    let delayed = MacInputSession(output: output, store: store, typing: typing) { request in
      try? await Task.sleep(for: .milliseconds(80))
      return await LearningEngine.shared.local(request).first
    }
    for action in 0..<5 {
      let field = Host()
      field.type(delayed, "wkwhzgnhdh")
      precondition(field.send(delayed, " ", 49))
      await Task.yield()
      switch action {
      case 0: field.type(delayed, "ni")
      case 1: field.identifier = UUID().uuidString
      case 2: field.secure = true
      case 3: field.view.setSelectedRange(NSRange(location: 0, length: 0))
      default: delayed.reset()
      }
      try await Task.sleep(for: .milliseconds(140))
      precondition(output.lesson == nil && field.commits == [original])
      delayed.reset()
    }
    print(
      "PASS secure event passthrough, changed field, missing geometry, cancellation, stale result after movement or deactivation"
    )

    let screen = NSRect(x: -1400, y: 0, width: 1400, height: 800)
    let frame = InputPanel.frame(
      for: NSSize(width: 360, height: 160),
      caret: NSRect(x: -9, y: 5, width: 1, height: 17), screen: screen)
    precondition(screen.contains(frame) && frame.minY > 22)
    print("PASS secondary screen, right edge and below-caret overflow")
  }
}
