import Foundation
import Testing

@testable import YanwaiCore

struct PinyinAssistTests {
  private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent()
  private static func load(_ file: String) -> Pinyin {
    Pinyin(tsv: (try? String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)) ?? "")
  }
  private static let dictionary = load("Resources/Pinyin.tsv")
  private static let shortcuts = load("Keyboard/PinyinShortcuts.tsv")

  private func result(_ text: String, fuzzy: Bool = false) -> PinyinSuggestions {
    .init(
      input: text, dictionary: Self.dictionary, shortcuts: Self.shortcuts, fuzzy: fuzzy,
      preferred: nil)
  }

  @Test func initialsAndMixedInput() {
    for (input, expected) in [
      "wzlsl": "我在路上了", "nh": "你好", "nih": "你好", "wxq": "我想去", "wxqdwy": "我想去动物园", "woxq": "我想去",
      "wxqbwg": "我想去博物馆", "wsm": "为什么", "xx": "谢谢",
    ] {
      let matches = result(input)
      #expect(matches.choices.first == Candidate(text: expected, consumed: input.count), "\(input)")
      #expect(Set(matches.choices.map(\.text)).count == matches.choices.count)
    }
    #expect(result("wxqd").choices.contains(Candidate(text: "我想去", consumed: 3)))
  }

  @Test func explicitTypoAndFuzzyAlternatives() throws {
    let typed = result("nihoa")
    let first = try #require(typed.choices.first)
    #expect(first.text == "你好" && first.consumed == 5)
    #expect(typed.choices.filter { $0.text == "你好" }.count == 1)
    #expect(typed.hints[first] == .correction("nihao"))
    let exact = result("lihao", fuzzy: true)
    #expect(exact.choices.first?.text == "利好")
    #expect(exact.hints[Candidate(text: "你好", consumed: 5)] == .fuzzy("nihao"))
    #expect(!result("lihao").choices.contains(Candidate(text: "你好", consumed: 5)))
    #expect(result("lin", fuzzy: true).hints.values.contains(.fuzzy("ling")))
    #expect(result("zongguo", fuzzy: true).choices.contains(Candidate(text: "中国", consumed: 7)))
    for key in ["", "123", "你好", String(repeating: "a", count: Pinyin.maxInput + 1)] {
      #expect(result(key).choices.isEmpty)
    }
  }

  @Test func exactKeysKeepFirstChoiceAndAllShortcutRowsAreUsable() throws {
    let full = try String(
      contentsOf: Self.root.appendingPathComponent("Resources/Pinyin.tsv"), encoding: .utf8)
    for line in full.split(separator: "\n") {
      let parts = line.split(separator: "\t")
      let key = String(parts[0])
      let first = String(try #require(parts[1].split(separator: " ").first))
      let matches = result(key, fuzzy: true)
      if matches.choices.first?.text != first
        || Set(matches.choices.map(\.text)).count != matches.choices.count
      {
        Issue.record("Changed exact match or duplicate for \(key)")
        break
      }
    }
    let data = try String(
      contentsOf: Self.root.appendingPathComponent("Keyboard/PinyinShortcuts.tsv"), encoding: .utf8)
    var keys = Set<String>()
    for line in data.split(separator: "\n") {
      let parts = line.split(separator: "\t")
      let key = String(parts[0])
      let words = Self.shortcuts.direct(key)
      guard keys.insert(key).inserted, !words.isEmpty, words.count == Set(words).count else {
        Issue.record("Invalid shortcut row \(key)")
        return
      }
    }
    #expect(keys.count > 30000)
  }

  @MainActor @Test func compositionEditingAndCancellationNeverTouchHost() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = InputSession(
      defaults: defaults, shortcutsDictionary: Self.shortcuts, dictionary: { Self.dictionary })
    var host = ""
    session.insert = { host += $0 }
    session.delete = { Issue.record("Unexpected host deletion") }
    session.type("nihao", composing: true)
    session.moveInComposition(by: -2)
    #expect(session.compositionLabel == "nih│ao")
    session.backspace()
    #expect(session.pinyin == "niao")
    session.type("h", composing: true)
    #expect(session.pinyin == "nihao")
    session.moveInComposition(by: -48)
    session.backspace()
    session.cancelComposition()
    #expect(session.caret == 0 && host.isEmpty)
    session.type("nihoa", composing: true)
    session.type("。", composing: false)
    #expect(host == "nihoa。")
    session.type("wzlsl", composing: true)
    session.type("。", composing: false)
    #expect(host == "nihoa。我在路上了。")
    session.abbreviations = false
    session.type("wzlsl", composing: true)
    #expect(!session.choices.contains { $0.text == "我在路上了" })
  }

  @MainActor @Test func learningRequiresConsentAndTwoExplicitSelections() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    func open() -> InputSession {
      InputSession(
        defaults: defaults, shortcutsDictionary: Self.shortcuts, dictionary: { Self.dictionary })
    }
    let session = open()
    let pick = Candidate(text: "时", consumed: 3)
    func choose() {
      session.type("shi", composing: true)
      session.select(pick)
    }
    choose()
    #expect(session.rememberedCount == 0)
    session.rememberChoices = true
    session.clear(restricted: true)
    choose()
    session.clear(restricted: false)
    session.paused = true
    choose()
    #expect(session.rememberedCount == 0)
    session.paused = false
    choose()
    session.type("shi", composing: true)
    #expect(session.choices.first?.text == "是")
    session.select(pick)
    let next = open()
    next.type("shi", composing: true)
    #expect(next.choices.first == pick)
    next.paused = true
    #expect(next.choices.first?.text == "是")
    next.rememberChoices = false
    #expect(open().rememberedCount == 0)
  }
}
