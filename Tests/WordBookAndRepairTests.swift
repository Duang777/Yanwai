import Foundation
import Testing

@testable import YanwaiCore

@MainActor
struct WordBookAndRepairTests {
  private static func read(_ path: String) -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    return (try? Data(contentsOf: root.appendingPathComponent(path))) ?? Data()
  }
  private static let model = Conversation(
    tsv: String(decoding: read("Keyboard/Context.tsv"), as: UTF8.self))
  private static let dictionary = Pinyin(
    tsv: String(decoding: read("Resources/Pinyin.tsv"), as: UTF8.self))
  private static let shortcuts = Pinyin(
    tsv: String(decoding: read("Keyboard/PinyinShortcuts.tsv"), as: UTF8.self))
  private static let index = KeypadIndex(data: read("Keyboard/Keypad.tsv"))
  private static let repair = TypoRepair(model: model)

  private func withSession(_ body: (InputSession) throws -> Void) throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    try body(
      InputSession(
        defaults: defaults, conversation: Self.model, keypadIndex: Self.index,
        shortcutsDictionary: Self.shortcuts, dictionary: { Self.dictionary }))
  }

  @Test func spellingsAndAliasesRoundTrip() throws {
    let item = PersonalTerm.suggested("星河书屋", kind: .place)
    #expect(item.spelling == "xingheshuwu" && item.shortcut == "xhsw")
    #expect(PersonalTerm.clean("Lü Xiao") == "lvxiao")
    var book = PersonalDictionary()
    try book.save(item)
    let restored = try PersonalDictionary(data: JSONEncoder().encode(book.entries))
    #expect(restored == book)
    for key in ["xingheshuwu", "xhsw", "9479", "94644374898"] {
      #expect(restored.matches(key) == ["星河书屋"])
    }
    let renamed = PersonalTerm(
      id: item.id, text: "星河书屋", spelling: item.spelling, shortcut: "SHUWU", kind: .place)
    try book.save(renamed)
    #expect(book.entries.count == 1 && book.matches("xhsw").isEmpty)
    #expect(book.matches("shuwu") == ["星河书屋"])
    book.remove(item.id)
    #expect(book.matches(item.spelling).isEmpty)
  }

  @Test func collisionsPreserveCandidatesAndRejectDuplicates() throws {
    var book = PersonalDictionary()
    let first = PersonalTerm(text: "青禾", spelling: "qinghe", shortcut: "qh", kind: .person)
    let second = PersonalTerm(text: "清河", spelling: "qinghe", shortcut: "qh", kind: .place)
    try book.save(first)
    try book.save(second)
    #expect(book.matches("qh") == ["清河", "青禾"])
    #expect(book.matches("74") == ["清河", "青禾"])
    do {
      try book.save(.init(text: "青禾", spelling: "qinghe", shortcut: "aa", kind: .place))
      Issue.record("Unexpected duplicate")
    } catch PersonalDictionary.Failure.duplicate {}
    for bad in ["a", "123456", "密\n码", String(repeating: "我", count: 25)] {
      #expect(!PersonalTerm.suggested(bad).valid)
    }
    #expect(throws: PersonalDictionary.Failure.invalid) {
      _ = try PersonalDictionary(data: JSONEncoder().encode([first, first]))
    }
  }

  @Test func personalCandidatesAreExplicitScopedAndRemovable() throws {
    try withSession { typing in
      var book = PersonalDictionary()
      try book.save(.suggested("星河书屋", kind: .place))
      typing.reloadTerms(book)
      for code in ["9479", "xhsw", "xingheshuwu"] {
        typing.type(code, composing: true)
        let item = try #require(typing.choices.first)
        #expect(item.text == "星河书屋" && typing.hints[item] == .personal)
        #expect(typing.repairQuery() == nil)
        typing.clear()
      }
      typing.type("xhsw", composing: true)
      typing.paused = true
      #expect(!typing.choices.contains { $0.text == "星河书屋" })
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("xhsw", composing: true)
      #expect(!typing.choices.contains { $0.text == "星河书屋" })
      typing.clear(restricted: false)
      typing.type("xhsw", composing: true)
      typing.reloadTerms(PersonalDictionary())
      #expect(!typing.choices.contains { $0.text == "星河书屋" })
    }
  }

  @Test func personalPlacesParticipateInSentences() throws {
    try withSession { typing in
      var book = PersonalDictionary()
      try book.save(.suggested("星河书屋", kind: .place))
      typing.reloadTerms(book)
      for input in ["womingtianquxingheshuwu", KeypadIndex.code("womingtianquxingheshuwu")] {
        typing.type(input, composing: true)
        #expect(typing.choices.first?.text == "我明天去星河书屋")
        #expect(typing.repairQuery() == nil)
        typing.clear()
      }
    }
  }

  @Test func suggestionsNeverWriteAndUndoRestoresKeys() throws {
    try withSession { typing in
      var writes = [String]()
      typing.insert = { writes.append($0) }
      let mistake = "mingtanshangwujiudianzaigongsikaihui"
      typing.type(mistake, composing: true)
      typing.moveInComposition(by: -4)
      let query = try #require(typing.repairQuery())
      let suggestion = try #require(Self.repair.suggestions(query).first)
      #expect(suggestion.text == "明天上午九点在公司开会")
      typing.applyRepair(suggestion)
      #expect(typing.pinyin == "mingtianshangwujiudianzaigongsikaihui")
      #expect(typing.choices.first?.text == suggestion.text && writes.isEmpty)
      typing.undoRepair()
      #expect(typing.pinyin == mistake && typing.caret == mistake.count - 4 && writes.isEmpty)
      typing.applyRepair(suggestion)
      #expect(typing.pinyin == mistake)
      let fresh = try #require(typing.repairQuery())
      typing.applyRepair(try #require(Self.repair.suggestions(fresh).first))
      typing.space()
      #expect(writes == [suggestion.text] && typing.undoSpelling == nil)
    }
  }

  @Test func supportedSingleEditsHaveValidAlignedPaths() throws {
    for word in [
      "mingtan", "mingtiian", "mingtain", "mingtian".replacingOccurrences(of: "t", with: "r"),
    ] {
      let query = RepairQuery(
        raw: word + "shangwujiudianzaigongsikaihui", revision: 1, previousWord: "")
      let options = Self.repair.suggestions(query)
      #expect(options.contains { $0.text == "明天上午九点在公司开会" }, "\(word)")
      #expect(options.count <= 3)
      for item in options {
        #expect(item.path.parts.map(\.spelling).joined() == item.corrected)
        #expect(item.path.consumed == item.corrected.count)
      }
    }
    let digits = KeypadIndex.code("mingtanshangwujiudianzaigongsikaihui")
    let suggestions = Self.repair.suggestions(.init(raw: digits, revision: 0, previousWord: ""))
    #expect(suggestions.first?.text == "明天上午九点在公司开会")
    #expect(!suggestions.contains { $0.text.contains("明晚上") })
    for item in suggestions {
      #expect(KeypadIndex.code(item.path.parts.map(\.spelling).joined()) == item.corrected)
    }
  }

  @Test func ineligibleOrStaleRequestsAreIgnored() throws {
    try withSession { typing in
      typing.type("mingtanshangwujiudianzaigongsikaihui", composing: true)
      let query = try #require(typing.repairQuery())
      let repair = try #require(Self.repair.suggestions(query).first)
      typing.clear(restricted: true)
      typing.type(repair.query.raw, composing: true)
      #expect(typing.repairQuery() == nil)
      typing.applyRepair(repair)
      #expect(typing.pinyin == repair.query.raw)
      typing.clear(restricted: false)
      typing.repairEnabled = false
      typing.type(repair.query.raw, composing: true)
      #expect(typing.repairQuery() == nil)
    }
    for key in [
      "", "nihao", "mingtianshangwujiudianzaigongsikaihui", "woyongPDF", "mingtan234",
      String(repeating: "9", count: 161),
    ] {
      #expect(Self.repair.suggestions(.init(raw: key, revision: 1, previousWord: "")).isEmpty)
    }
  }
}
