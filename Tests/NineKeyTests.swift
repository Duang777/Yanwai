import Foundation
import Testing

@testable import YanwaiCore

struct NineKeyTests {
  private static let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent()
  private static func resource(_ path: String) -> Data {
    (try? Data(contentsOf: base.appendingPathComponent(path))) ?? Data()
  }
  private static let lexicon = Pinyin(
    tsv: String(decoding: resource("Resources/Pinyin.tsv"), as: UTF8.self))
  private static let initials = Pinyin(
    tsv: String(decoding: resource("Keyboard/PinyinShortcuts.tsv"), as: UTF8.self))
  private static let table = KeypadIndex(data: resource("Keyboard/Keypad.tsv"))

  @MainActor private func withSession(_ body: (InputSession, UserDefaults) throws -> Void) throws {
    let name = "Keypad." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    try body(
      InputSession(
        defaults: defaults,
        conversation: Conversation(
          tsv: String(decoding: Self.resource("Keyboard/Context.tsv"), as: UTF8.self)),
        keypadIndex: Self.table, shortcutsDictionary: Self.initials,
        dictionary: { Self.lexicon }), defaults)
  }

  @Test func digitIndexCoversEverySpelling() throws {
    #expect(KeypadIndex.code("ABCdefGHIjklMNOpqrsTUVwxyz") == "22233344455566677778889999")
    let rows = String(decoding: Self.resource("Resources/Pinyin.tsv"), as: UTF8.self).split(
      separator: "\n")
    #expect(rows.count > 25000)
    for line in rows {
      let key = String(line.prefix { $0 != "\t" })
      let number = KeypadIndex.code(key)
      if !Self.table.words("p" + number).contains(key) {
        Issue.record("Missing \(key) in \(number)")
        return
      }
    }
    #expect(Self.table.words("p").isEmpty)
    #expect(Self.table.words("p64").contains("mi"))
    #expect(Self.table.words("e4663").contains("home"))
    #expect(KeypadIndex(data: Data()).words("p64").isEmpty)
  }

  @MainActor @Test func normalPhrasesAndInitialsAreNotDisplacedByEnglish() throws {
    try withSession { session, _ in
      for (text, expected) in [
        ("nihao", "你好"), ("zaijian", "再见"), ("wozailushangle", "我在路上了"), ("wzlsl", "我在路上了"),
        ("mingtiankaihui", "明天开会"), ("woshizhongguoren", "我是中国人"),
        ("woxiangqudongwuyuan", "我想去动物园"), ("keyibangwokaiyixiachuangma", "可以帮我开一下窗吗"),
        ("xiexie", "谢谢"), ("qugongyuan", "去公园"), ("woaini", "我爱你"),
      ] {
        let digits = KeypadIndex.code(text)
        session.type(digits, composing: true)
        #expect(
          session.choices.first == Candidate(text: expected, consumed: digits.count), "\(text)")
        #expect(session.choices.count == Set(session.choices.map(\.text)).count)
        session.cancelComposition()
      }
    }
  }

  @MainActor @Test func spellingsCanBeFilteredWithoutWritingAndPrefixesPreserveTheSuffix() throws {
    try withSession { session, _ in
      var host = ""
      session.insert = { host += $0 }
      session.type("64426", composing: true)
      #expect(session.suggestions(from: .zh).first?.text(.en) == "Hello!")
      #expect(session.translationInput(at: session.revision) == nil)
      session.chooseReading("mi")
      #expect(session.choices.first?.text == "米" && session.chosenReading == "mi")
      session.chooseReading("mi")
      #expect(session.choices.first?.text == "你好")
      session.chooseReading("ni")
      #expect(host.isEmpty)
      session.space()
      #expect(host == "你" && session.pinyin == "426")
      #expect(session.chosenReading == nil)
      session.space()
      #expect(host == "你好")
      session.type("64", composing: true)
      session.chooseReading("mi")
      session.clear(restricted: true)
      #expect(session.chosenReading == nil && session.readings.isEmpty && session.recent.isEmpty)
    }
  }

  @MainActor @Test func changeKeyboardMidWordAndEditBeforeCommitting() throws {
    try withSession { session, defaults in
      var host = ""
      session.insert = { host += $0 }
      session.nineKeys = true
      session.type("64", composing: true)
      session.nineKeys = false
      session.type("hao", composing: true)
      #expect(session.pinyin == "64hao" && host.isEmpty)
      session.space()
      #expect(host == "你好")
      session.type("ni", composing: true)
      session.nineKeys = true
      session.type("426", composing: true)
      #expect(session.choices.first?.text == "你好")
      session.moveInComposition(by: -1)
      session.backspace()
      #expect(session.pinyin == "ni46")
      session.type("2", composing: true)
      session.type("。", composing: false)
      #expect(host == "你好你好。")
      #expect(InputSession(defaults: defaults).nineKeys)
    }
  }

  @MainActor @Test func bilingualPhrasesWorkOnBothLayouts() throws {
    try withSession { session, _ in
      for (raw, expected) in [
        ("woyongiphone", "我用 iPhone"), ("fagepdfgeiwo", "发个 PDF 给我"), ("wozaiwechat", "我在 WeChat"),
        ("xiazaipdf", "下载 PDF"), ("woyongswiftui", "我用 SwiftUI"), ("github", "GitHub"),
        ("apple", "Apple"),
      ] {
        for input in [raw, KeypadIndex.code(raw)] {
          session.type(input, composing: true)
          #expect(session.choices.first?.text == expected, "\(input)")
          session.cancelComposition()
        }
      }
      session.type("ai", composing: true)
      #expect(session.choices.first?.text == "爱" && session.choices.contains { $0.text == "AI" })
      session.cancelComposition()
      session.type("UIKit", composing: true)
      #expect(session.choices.contains { $0.text == "UIKit" })
      session.cancelComposition()
      session.type("woyongkeyboard", composing: true)
      #expect(session.choices.contains { $0.text == "我用 keyboard" })
    }
  }

  @MainActor @Test func englishFilterAndRawDigits() throws {
    try withSession { session, _ in
      var host = ""
      session.insert = { host += $0 }
      session.type("4663", composing: true)
      session.filterEnglish()
      #expect(session.englishOnly && session.choices.contains { $0.text == "good" })
      #expect(session.choices.allSatisfy { $0.text.allSatisfy(MixedInput.latin) })
      let home = try #require(session.choices.first { $0.text == "home" })
      session.select(home)
      #expect(!session.englishOnly && host == "home")
      session.type("733", composing: true)
      session.confirmLiteral()
      #expect(host == "home733")
      #expect(session.translationInput(at: session.revision) == nil)
    }
  }

  @MainActor @Test func spacingIsLocalOptionalAndNeverRequiresHostEdits() throws {
    try withSession { session, defaults in
      var host = ""
      session.insert = { host += $0 }
      session.delete = { Issue.record("Unexpected delete") }
      session.type("发个", composing: false)
      for c in "PDF" { session.typeInlineLetter(String(c)) }
      session.type("geiwo", composing: true)
      session.type("。", composing: false)
      #expect(host == "发个 PDF 给我。")
      #expect(session.translationInput(at: session.revision) == host)
      session.mixedSpacing = false
      session.type("woyongiphone", composing: true)
      session.space()
      #expect(host == "发个 PDF 给我。我用iPhone")
      session.mixedInput = false
      session.type("iphone", composing: true)
      #expect(!session.choices.contains { $0.text == "iPhone" })
      #expect(
        !InputSession(defaults: defaults).mixedSpacing
          && !InputSession(defaults: defaults).mixedInput)
    }
  }

  @MainActor @Test func invalidInputAndMissingIndexNeverCommitDigitsImplicitly() throws {
    let session = InputSession(
      keypadIndex: KeypadIndex(data: Data()), shortcutsDictionary: Self.initials,
      dictionary: { Self.lexicon })
    var host = ""
    session.insert = { host += $0 }
    session.type("012", composing: true)
    #expect(session.pinyin.isEmpty)
    session.type("666666", composing: true)
    session.space()
    session.type("。", composing: false)
    #expect(host.isEmpty && session.pinyin == "666666")
    session.clear()
    session.type(String(repeating: "9", count: Pinyin.maxInput), composing: true)
    session.type("2", composing: true)
    #expect(session.pinyin.count == Pinyin.maxInput)
    session.cancelComposition()
    #expect(host.isEmpty)
  }
}
