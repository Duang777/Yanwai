import AppKit
import Carbon
import InputMethodKit

extension MacInputSession {
  /// Keep AppKit on this side of the boundary. Never retain or dispatch NSEvent.
  func handle(_ event: NSEvent, target: TextTarget) -> Bool {
    guard event.type == .keyDown else { return false }
    var modifiers: Set<InputKey.Modifier> = []
    let flags = event.modifierFlags
    if flags.contains(.command) { modifiers.insert(.command) }
    if flags.contains(.control) { modifiers.insert(.control) }
    if flags.contains(.option) { modifiers.insert(.option) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    if flags.contains(.capsLock) { modifiers.insert(.capsLock) }
    let key = InputKey(
      code: event.keyCode, text: event.characters ?? "",
      unmodified: event.charactersIgnoringModifiers ?? "", modifiers: modifiers,
      repeated: event.isARepeat)
    return handle(key, target: target)
  }
}

/// Only the current IMK client supplies the caret or accepts an insertion.
@MainActor
private final class InputTarget: TextTarget {
  private let input: IMKTextInput
  init(_ input: IMKTextInput) { self.input = input }
  var identifier: String { input.uniqueClientIdentifierString() ?? "" }
  var secure: Bool { IsSecureEventInputEnabled() }
  var selection: NSRange { input.selectedRange() }
  var windowLevel: Int { Int(input.windowLevel()) }
  var caret: NSRect {
    var rect = NSRect.zero
    // The IMK index is relative to marked text. Without a mark, zero asks
    // for the current insertion point, even in the middle of a document.
    _ = input.attributes(forCharacterIndex: 0, lineHeightRectangle: &rect)
    return rect
  }
  func insert(_ text: String) {
    input.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
  }
}

/// Only the main actor owns session state. The ObjC controller itself
/// never needs to cross isolation boundaries.
@MainActor
private final class SessionBridge {
  private static weak var active: SessionBridge?
  private static let cards = StudyStore()
  private var session: MacInputSession?

  nonisolated init() {}

  func activate() {
    Self.active?.end()
    Self.active = self
    session = MacInputSession(output: InputPanel(), store: Self.cards)
  }

  func handle(_ event: NSEvent, client: IMKTextInput) -> Bool {
    guard event.type == .keyDown else {
      session?.reset()
      return false
    }
    // Only the system activation callback may begin a session. Never
    // recreate it from a late event after another input source took over.
    guard Self.active === self, let session else { return false }
    return session.handle(event, target: InputTarget(client))
  }

  func finish(_ client: IMKTextInput) {
    session?.finishLiteral(target: InputTarget(client))
  }

  func hide() { session?.reset() }

  func end() {
    session?.reset()
    session = nil
    if Self.active === self { Self.active = nil }
  }
}

@objc(YanwaiInputController)
final class YanwaiInputController: IMKInputController {
  private let bridge = SessionBridge()

  override func activateServer(_ sender: Any!) {
    guard Thread.isMainThread else { return }
    MainActor.assumeIsolated { [bridge] in bridge.activate() }
  }

  override func recognizedEvents(_ sender: Any!) -> Int {
    Int(NSEvent.EventTypeMask([.keyDown, .leftMouseDown, .rightMouseDown]).rawValue)
  }

  // IMK's ObjC callbacks lack actor annotations. Borrow arguments only on
  // the verified main thread. Never dispatch an NSEvent across queues.
  override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
    guard Thread.isMainThread else { return false }
    nonisolated(unsafe) let event = event
    nonisolated(unsafe) let sender = sender
    return MainActor.assumeIsolated { [bridge] in
      guard let event, let client = sender as? IMKTextInput else { return false }
      return bridge.handle(event, client: client)
    }
  }

  override func commitComposition(_ sender: Any!) {
    guard Thread.isMainThread else { return }
    nonisolated(unsafe) let sender = sender
    MainActor.assumeIsolated { [bridge] in
      if let client = sender as? IMKTextInput { bridge.finish(client) }
    }
  }

  override func hidePalettes() {
    guard Thread.isMainThread else { return }
    MainActor.assumeIsolated { [bridge] in bridge.hide() }
  }

  override func inputControllerWillClose() { end() }
  override func deactivateServer(_ sender: Any!) { end() }

  private func end() {
    guard Thread.isMainThread else { return }
    MainActor.assumeIsolated { [bridge] in bridge.end() }
  }
}
