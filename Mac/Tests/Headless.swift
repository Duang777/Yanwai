import Foundation

// No native event, text view, application, input source or speech engine.
@MainActor
private final class Document: TextTarget {
  var identifier = UUID().uuidString
  private var range = NSRange(location: 0, length: 0)
  private(set) var selectionReads = 0
  var selection: NSRange {
    get {
      selectionReads += 1
      return range
    }
    set { range = newValue }
  }
  var secure = false
  var caret = NSMakeRect(180, 90, 1, 18)
  let windowLevel = 0
  var inserts: [String] = []
  var onInsert: (() -> Void)?

  func insert(_ text: String) {
    inserts.append(text)
    selection = NSRange(location: selection.location + text.utf16.count, length: 0)
    onInsert?()
  }

  func send(
    _ session: MacInputSession, _ text: String, _ code: UInt16 = 0,
    _ modifiers: Set<InputKey.Modifier> = [], repeated: Bool = false
  ) -> Bool {
    session.handle(
      InputKey(code: code, text: text, unmodified: text, modifiers: modifiers, repeated: repeated),
      target: self)
  }

  func type(_ session: MacInputSession, _ text: String) {
    for c in text { precondition(send(session, String(c)), "rejected draft: " + text) }
  }
}

@MainActor
private final class Buffer: InputOutput {
  var content: InputDisplay?
  var visible = true
  var audio: String?
  var lesson: Lesson? {
    if case .lesson(let item, _) = content { return item }
    return nil
  }
  func show(_ content: InputDisplay, at caret: NSRect, level: Int) -> Bool {
    self.content = visible ? content : nil
    return visible
  }
  func hide() { content = nil }
  func speak(_ english: String) { audio = english }
  func stop() { audio = nil }

  func waitForLesson() async throws {
    for _ in 0..<200 {
      if lesson != nil { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    fatalError("Missing lesson")
  }
}

@main
enum LogicTests {
  @MainActor static func main() async throws {
    let domain = "YanwaiHeadless." + UUID().uuidString
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }
    let store = StudyStore(defaults: defaults)
    let output = Buffer()
    let typing = InputSession(defaults: defaults)
    let session = MacInputSession(output: output, store: store, typing: typing)
    let shortcut: Set<InputKey.Modifier> = [.control, .shift]
    let full = "wokaiwanhuizaigeinihuidianhua"
    let chinese = "我开完会再给你回电话"
    let translation = "I’ll call you back after the meeting."
    let doc = Document()

    output.visible = false
    precondition(!doc.send(session, "w"))
    precondition(doc.inserts.isEmpty && typing.pinyin.isEmpty)
    output.visible = true
    doc.type(session, "hel")
    output.visible = false
    precondition(!doc.send(session, "p"))
    precondition(doc.inserts == ["hel"] && typing.pinyin.isEmpty)
    output.visible = true
    doc.type(session, "wo")
    doc.caret = NSRect()
    precondition(!doc.send(session, "m"))
    precondition(doc.inserts == ["hel", "wo"] && typing.pinyin.isEmpty)
    print("PASS unavailable panel and lost geometry return current key without ghost drafts")

    let field = Document()
    field.type(session, full)
    precondition(field.inserts.isEmpty)
    field.onInsert = { [weak field, weak session] in
      if let field, let session { session.finishLiteral(target: field) }
    }
    precondition(field.send(session, " ", 49))
    try await output.waitForLesson()
    precondition(field.inserts == [chinese] && output.lesson?.text(.en) == translation)
    precondition(field.send(session, "s", 1, shortcut) && store.cards.count == 1)
    precondition(field.send(session, "r", 15, shortcut))
    guard case .practice(let round) = output.content else { fatalError("No practice") }
    precondition(round.quiz.answer == "call you back")
    let answer = round.quiz.options.firstIndex { $0.text == round.quiz.answer }! + 1
    precondition(field.send(session, String(answer), 18))
    precondition(field.send(session, String(answer), 18, repeated: true))
    precondition(store.cards[0].history?.correct == 1 && field.inserts == [chinese])
    precondition(field.send(session, "l", 37, shortcut) && output.audio == translation)
    precondition(field.send(session, "", 53) && output.audio == nil)
    precondition(field.send(session, "r", 15, shortcut))
    field.identifier = UUID().uuidString
    precondition(!field.send(session, "1", 18))
    precondition(output.content == nil && store.cards[0].history?.correct == 1)
    print("PASS single commit, save, review, no answer injection or stale grading")

    for (pinyin, chinese, english, focus) in [
      (
        "ruguomingtianxiayuwomenjiubuqupashanle", "如果明天下雨我们就不去爬山了",
        "If it rains tomorrow, we won’t go hiking.", "won’t go hiking"
      ),
      (
        "ruguomingtiantianqihaowomenjiuyiqiqugongyuansanbu", "如果明天天气好我们就一起去公园散步",
        "If the weather is nice tomorrow, we’ll go for a walk in the park together.",
        "go for a walk"
      ),
    ] {
      let input = Document()
      input.type(session, pinyin)
      precondition(input.inserts.isEmpty)
      precondition(input.send(session, " ", 49))
      try await output.waitForLesson()
      precondition(input.inserts == [chinese] && output.lesson?.text(.en) == english)
      precondition(output.lesson?.segments(.en).1 == focus)
    }
    for (first, last, english) in [
      ("huidianhua", "faxiaoxi", "send a message"),
      ("faxiaoxi", "huidianhua", "call back"),
    ] {
      let message = Document()
      for raw in ["wokaiwanhui", "xiangeini", first, "huijia", "zaigeita", last] {
        message.type(session, raw)
        precondition(message.send(session, " ", 49))
      }
      try await output.waitForLesson()
      precondition(message.inserts.count == 6)
      precondition(output.lesson?.personal?.kind == .word)
      precondition(output.lesson?.text(.en) == english)
      precondition(output.lesson?.text(.zh) == message.inserts.last)
    }
    print("PASS latest phrase in both action orders after six commits")

    let staged = Document()
    staged.type(session, "ruguomingtianxiayu")
    precondition(staged.send(session, " ", 49))
    staged.type(session, "wmjb")
    guard case .choices(_, _, 0, let plan) = output.content else {
      fatalError("Missing weather hint")
    }
    precondition(staged.inserts == ["如果明天下雨"] && plan == "我们就不去爬山了")
    precondition(staged.send(session, "\t", 48))
    try await output.waitForLesson()
    precondition(staged.inserts == ["如果明天下雨", "我们就不去爬山了"])
    precondition(output.lesson?.text(.en) == "If it rains tomorrow, we won’t go hiking.")
    print("PASS complete and staged weather plans, polarity and English highlights")

    for tab in [true, false] {
      let field = Document()
      field.type(session, "wokaiwanhui")
      precondition(field.send(session, " ", 49))
      field.type(session, "zgn")
      guard case .choices(_, let words, 0, let hint) = output.content else {
        fatalError("No choices")
      }
      precondition(hint == "再给你回电话" && words.first != hint)
      if tab {
        precondition(field.send(session, "\t", 48))
        try await output.waitForLesson()
        precondition(field.inserts == ["我开完会", "再给你回电话"])
        precondition(output.lesson?.text(.en) == translation)
        precondition(!field.send(session, "\t", 48))
      } else {
        precondition(field.send(session, " ", 49))
        precondition(field.inserts.last == words.first)
      }
    }
    print("PASS Tab accepts displayed continuation, space keeps ordinary candidate")

    let appointment = Document()
    appointment.type(session, "wmmtxw")
    precondition(appointment.send(session, " ", 49))
    appointment.type(session, "zgs")
    precondition(appointment.send(session, "\t", 48))
    try await output.waitForLesson()
    precondition(appointment.inserts == ["我们明天下午", "在公司见面"])
    precondition(output.lesson?.text(.en) == "We’re meeting at the office tomorrow afternoon.")
    precondition(appointment.send(session, "s", 1, shortcut))
    precondition(appointment.send(session, "r", 15, shortcut))
    guard case .practice(let due) = output.content else { fatalError("Missing due card") }
    precondition(due.count == 2 && due.quiz.answer == "at the office")
    let wrong = due.quiz.options.firstIndex { $0.text != due.quiz.answer }! + 1
    precondition(appointment.send(session, String(wrong), 18))
    precondition(store.cards.first?.history?.missed == 1)
    precondition(appointment.send(session, "r", 15, shortcut))
    guard case .practice(let next) = output.content else { fatalError("Expected second card") }
    precondition(next.quiz.answer == "call you back" && next.last)
    precondition(appointment.send(session, "", 53) && output.content == nil)
    precondition(appointment.inserts.count == 2)
    print("PASS appointment, due-first ordering, one mistake, next question without text insertion")

    let privacy = Document()
    privacy.type(session, "mima")
    precondition(privacy.send(session, " ", 49) && privacy.inserts.last == "密码")
    precondition(!privacy.send(session, "r", 15, shortcut))
    privacy.type(session, "ni")
    privacy.secure = true
    precondition(!privacy.send(session, " ", 49) && typing.pinyin.isEmpty)
    precondition(!privacy.send(session, "r", 15, shortcut) && output.content == nil)
    privacy.secure = false
    typing.paused = true
    precondition(!privacy.send(session, "r", 15, shortcut))
    typing.paused = false
    for flags: Set<InputKey.Modifier> in [[.command], [.option], [.control], [.command, .shift]] {
      privacy.type(session, "pin")
      let reads = privacy.selectionReads
      precondition(!privacy.send(session, "c", 8, flags))
      precondition(reads == privacy.selectionReads)
      precondition(typing.pinyin.isEmpty && privacy.inserts == ["密码"])
    }
    precondition(privacy.send(session, "e", 14, shortcut))
    let reads = privacy.selectionReads
    for letter in "hello world" { precondition(!privacy.send(session, String(letter))) }
    precondition(privacy.selectionReads == reads)
    precondition(privacy.send(session, "e", 14, shortcut))
    print("PASS private fields, sensitive prefixes, pause, English and app shortcuts")
    session.reset()
  }
}
