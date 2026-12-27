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

  @MainActor @Test func compactSentencesCombineInitialsAndFullWords() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      for (key, target) in [
        ("wmmtzgskh", "我们明天在公司开会"), ("womenmtzgskaihui", "我们明天在公司开会"),
        ("mingtianxwsdkh", "明天下午三点开会"), ("nixianzaiykma", "你现在有空吗"),
      ] {
        for raw in [key, KeypadIndex.code(key)] {
          typing.clear()
          for letter in raw {
            typing.type(String(letter), composing: true)
            if typing.pinyin.count == 4 { typing.toggleCompact() }
          }
          #expect(
            typing.choices.first == Candidate(text: target, consumed: raw.count),
            "\(raw) \(typing.choices.first?.text ?? "")")
          #expect(typing.compactPaths.allSatisfy { $0.consumed == raw.count })
          #expect(typing.repairQuery() == nil && host.isEmpty)
          typing.space()
          #expect(host == target && !typing.compactMode)
          host = ""
        }
      }
    }
  }

  @MainActor @Test func compactFilterAndReturnPreserveOriginalMask() throws {
    try withSession { typing, _ in
      let raw = KeypadIndex.code("wmmtzgskh")
      typing.type(raw, composing: true)
      let ordinary = typing.choices
      typing.toggleCompact()
      let version = typing.revision
      let lead = try #require(typing.compactLeads.first { $0.text == "我" })
      typing.chooseCompactLead(lead, at: version - 1)
      #expect(typing.compactLead == nil)
      typing.chooseCompactLead(lead, at: version)
      #expect(typing.choices.first?.text == "我明天在公司开会")
      #expect(typing.compactPaths.allSatisfy { $0.parts.first == lead })
      typing.toggleCompact()
      #expect(typing.choices == ordinary && typing.pinyin == raw)
      typing.toggleCompact()
      typing.chooseCompactLead(lead, at: typing.revision)
      typing.moveInComposition(by: -raw.count)
      typing.type("2", composing: true)
      #expect(typing.compactLead == nil)
    }
  }

  @MainActor @Test func compactExpansionRemainsEditableAndReversible() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      for raw in ["wmmtzgskh", KeypadIndex.code("wmmtzgskh"), "wmmt" + KeypadIndex.code("zgskh")] {
        typing.clear()
        typing.type(raw, composing: true)
        typing.toggleCompact()
        typing.moveInComposition(by: -2)
        let item = try #require(typing.choices.first)
        let before = typing.revision
        typing.expandCompact(item, at: before - 1)
        #expect(!typing.canRestoreCompact)
        typing.expandCompact(item, at: before)
        #expect(typing.sentence?.text == item.text && !typing.compactMode)
        #expect(typing.pinyin.count == "womenmingtianzaigongsikaihui".count)
        typing.restoreCompact()
        #expect(typing.pinyin == raw && typing.caret == raw.count - 2 && typing.compactMode)
        typing.expandCompact(item, at: typing.revision)
        var parts = try #require(typing.sentence?.parts)
        let place = try #require(parts.firstIndex { $0.text == "公司" })
        parts[place].text = "会议室"
        #expect(typing.continueSentence(parts, at: typing.revision))
        #expect(!typing.canRestoreCompact && typing.choices.first?.text == "我们明天在会议室开会")
        #expect(host.isEmpty)
      }
    }
  }

  @MainActor @Test func compactClearsOnPauseAndNeverWritesUnmatchedInput() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.type("zzzz", composing: true)
      typing.toggleCompact()
      for _ in 0..<3 { typing.backspace() }
      typing.space()
      typing.type("。", composing: false)
      #expect(host.isEmpty && typing.pinyin == "z")
      typing.paused = true
      #expect(!typing.compactMode && !typing.canToggleCompact)
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("wmmtzgskh", composing: true)
      typing.toggleCompact()
      #expect(!typing.compactMode)
      typing.clear(restricted: false)
      typing.type("wmmtzgskh", composing: true)
      typing.abbreviations = false
      #expect(!typing.canToggleCompact)
      typing.abbreviations = true
      typing.toggleCompact()
      typing.cancelComposition()
      #expect(typing.compactPaths.isEmpty && typing.compactLeads.isEmpty && !typing.compactMode)
    }
  }

  @MainActor @Test func chosenReadingSurvivesTypingUntilEditedOrReleased() throws {
    try withSession { typing, _ in
      let raw = KeypadIndex.code("xiayu")
      typing.type(raw, composing: true)
      typing.chooseReading("xiayu")
      typing.type(KeypadIndex.code("lejidedaisan"), composing: true)
      #expect(typing.fixedReading == "xiayu")
      #expect(typing.choices.first?.text == "下雨了记得带伞")
      #expect(!typing.choices.contains(where: { $0.text.hasPrefix("下午") }))
      #expect(typing.repairQuery() == nil && !typing.canToggleCompact)
      typing.chooseReading("xiayu")
      #expect(typing.fixedReading == nil && typing.pinyin == KeypadIndex.code("xiayulejidedaisan"))
      typing.clear()
      typing.type(raw, composing: true)
      typing.chooseReading("xiawu")
      typing.nineKeys = false
      typing.type("sandian", composing: true)
      #expect(typing.fixedReading == "xiawu" && typing.pinyin == raw + "sandian")
      typing.moveInComposition(by: -"sandian".count)
      typing.backspace()
      #expect(typing.fixedReading == nil)
    }
  }

  @MainActor @Test func otherShortReadingsSurviveEditingANonFirstChoice() throws {
    try withSession { typing, _ in
      typing.type("966894754", composing: true)
      typing.toggleCompact()
      let candidate = try #require(typing.choices.first { $0.text == "我们明天在公司集合" })
      typing.expandCompact(candidate, at: typing.revision)
      var parts = try #require(typing.sentence?.parts)
      let end = try #require(parts.firstIndex { $0.text == "集合" })
      #expect(typing.alternatives(for: parts[end]).contains("开会"))
      parts[end].text = "开会"
      #expect(typing.continueSentence(parts, at: typing.revision))
      typing.type("22", composing: true)
      #expect(typing.sentence?.text == "我们明天在公司开会吧" && typing.recent.isEmpty)
    }
  }

  @MainActor @Test func editedReadingDoesNotKeepAnOldConstraint() throws {
    try withSession { typing, _ in
      typing.type("94298", composing: true)
      typing.chooseReading("xiawu")
      typing.type(KeypadIndex.code("sandianjian"), composing: true)
      var parts = try #require(typing.sentence?.parts)
      #expect(typing.fixedReading == "xiawu")
      parts[0].text = "上午"
      #expect(typing.continueSentence(parts, at: typing.revision))
      #expect(typing.fixedReading == nil && typing.pinyin == KeypadIndex.code("shangwusandianjian"))
      #expect(typing.choices.first?.text == "上午三点见")
    }
  }

  @MainActor @Test func veryLongCompactDraftCannotExpandBeyondTheKeyLimit() throws {
    try withSession { typing, _ in
      let raw = String(repeating: "wmmtzgskh", count: 7)
      typing.type(raw, composing: true)
      typing.toggleCompact()
      let candidate = try #require(typing.choices.first)
      #expect(!typing.canExpandCompact(candidate))
      typing.expandCompact(candidate, at: typing.revision)
      #expect(typing.compactMode && typing.pinyin == raw)
      typing.clear()
      #expect(typing.compactLead == nil && !typing.canRestoreCompact)
    }
  }
}
