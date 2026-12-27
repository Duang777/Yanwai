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
  private static let extended = ExtendedLexicon(data: resource("Keyboard/Extended.tsv"))
  private static let table = KeypadIndex(data: resource("Keyboard/Keypad.tsv"))

  @MainActor private func withSession(_ body: (InputSession, UserDefaults) throws -> Void) throws {
    let name = "Keypad." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    try body(
      InputSession(
        defaults: defaults,
        conversation: Conversation(
          tsv: String(decoding: Self.resource("Keyboard/Context.tsv"), as: UTF8.self),
          extended: Self.extended),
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

  @Test func extendedIndexHonorsLiteralKeysAndFileBoundaries() {
    let lexicon = ExtendedLexicon(data: Data("23\tad/甲乙\n234\tadi/甲乙丙 bei/贝伊\n99\txx/学习".utf8))
    #expect(lexicon.matches("23").map(\.text) == ["甲乙"])
    #expect(lexicon.matches("b34").map(\.text) == ["贝伊"])
    #expect(lexicon.matches("99").first?.text == "学习")
    #expect(lexicon.matches("24").isEmpty)
    #expect(lexicon.matches("2").isEmpty)
    #expect(ExtendedLexicon(data: Data()).matches("23").isEmpty)
    for (key, word) in [
      ("beihaigongyuan", "北海公园"), ("diqiuyi", "地球仪"), ("gaodengshuxue", "高等数学"), ("zixishi", "自习室"),
    ] {
      #expect(Self.extended.matches(key).contains { $0.text == word })
      #expect(Self.extended.matches(KeypadIndex.code(key)).contains { $0.text == word })
    }
  }

  @MainActor @Test func newTermsComposeOnBothKeyboards() throws {
    try withSession { typing, _ in
      for (roman, expected) in [
        ("woxiangquzixishi", "我想去自习室"), ("wozaikuaidiguidengni", "我在快递柜等你"),
        ("qingbashouhuodizhifageiwo", "请把收货地址发给我"), ("dengwokaiwanhuizaigennilianxi", "等我开完会再跟你联系"),
      ] {
        for key in [roman, KeypadIndex.code(roman)] {
          typing.clear()
          typing.type(key, composing: true)
          #expect(
            typing.choices.first == Candidate(text: expected, consumed: key.count),
            "\(key) \(typing.choices.prefix(3))")
        }
      }
      typing.clear()
      typing.type("9494744", composing: true)
      #expect(typing.choices.first?.text == "自习室" && typing.readings.first == "zixishi")
      typing.chooseReading("xiyishi")
      #expect(typing.choices.first?.text == "洗衣室")
      #expect(!typing.choices.contains { $0.text == "自习室" })
    }
  }

  @MainActor @Test func learnAcrossReadingsAndForgetOneCode() throws {
    try withSession { typing, defaults in
      #expect(!typing.learnNineKeys)
      let rice = Candidate(text: "米", consumed: 2)
      typing.type("64", composing: true)
      typing.select(rice)
      #expect(typing.habitCount == 0)
      typing.learnNineKeys = true
      for _ in 0..<2 {
        typing.clear()
        typing.type("64", composing: true)
        #expect(typing.choices.first?.text == "你")
        typing.select(rice)
      }
      let restored = InputSession(
        defaults: defaults, keypadIndex: Self.table, shortcutsDictionary: Self.initials,
        dictionary: { Self.lexicon })
      restored.type("64", composing: true)
      #expect(restored.choices.first == rice && restored.bestReading == "mi")
      restored.chooseReading("ni")
      #expect(restored.choices.first?.text == "你" && restored.preferredNineKey == nil)
      restored.chooseReading("ni")
      restored.forgetCurrentCode(at: restored.revision - 1)
      #expect(restored.preferredNineKey == rice)
      restored.forgetCurrentCode(at: restored.revision)
      #expect(restored.choices.first?.text == "你" && restored.habitCount == 0)
      #expect(defaults.data(forKey: TypingHabits.key) == nil)
    }
  }

  @MainActor @Test func habitsDoNotLearnAutomaticOrPrivateInput() throws {
    try withSession { typing, defaults in
      typing.learnNineKeys = true
      for _ in 0..<2 {
        typing.type("64", composing: true)
        typing.space()
      }
      var personal = PersonalDictionary()
      try personal.save(
        .init(text: "星河书屋", spelling: "xingheshuwu", shortcut: "xhsw", kind: .place))
      typing.reloadTerms(personal)
      typing.type("9479", composing: true)
      let entry = try #require(typing.choices.first)
      #expect(entry.text == "星河书屋")
      typing.select(entry)
      typing.paused = true
      typing.type("64", composing: true)
      typing.select(Candidate(text: "米", consumed: 2))
      typing.paused = false
      typing.clear(restricted: true)
      typing.type("64", composing: true)
      typing.select(Candidate(text: "米", consumed: 2))
      #expect(typing.habitCount == 0 && defaults.data(forKey: TypingHabits.key) == nil)
    }
  }

  @MainActor @Test func personalShortcodesCanParticipateInCompactSentences() throws {
    try withSession { typing, _ in
      var book = PersonalDictionary()
      let entry = PersonalTerm(
        text: "星河书屋", spelling: "xingheshuwu", shortcut: "xhsw", kind: .place)
      try book.save(entry)
      typing.reloadTerms(book)
      for key in ["wmtqxhsw", KeypadIndex.code("wmtqxhsw")] {
        typing.clear()
        typing.type(key, composing: true)
        typing.toggleCompact()
        let path = try #require(typing.choices.first { $0.text == "我明天去星河书屋" }, "\(typing.choices)")
        typing.expandCompact(path, at: typing.revision)
        #expect(typing.sentence?.text == path.text)
        typing.restoreCompact()
      }
      book.remove(entry.id)
      typing.reloadTerms(book)
      #expect(!typing.choices.contains { $0.text.contains("星河书屋") })
    }
  }

  @MainActor @Test func compactLearningTracksTheRightSentenceAndItsOpening() throws {
    try withSession { typing, defaults in
      typing.learnNineKeys = true
      for _ in 0..<2 {
        typing.clear()
        typing.type("966894754", composing: true)
        typing.toggleCompact()
        let lead = try #require(typing.compactLeads.first { $0.text == "我" })
        typing.chooseCompactLead(lead, at: typing.revision)
        typing.select(try #require(typing.choices.first))
      }
      let stored = String(
        decoding: try #require(defaults.data(forKey: TypingHabits.key)), as: UTF8.self)
      #expect(!stored.contains("我明天") && !stored.contains("966894754"))
      typing.clear()
      typing.type("966894754", composing: true)
      #expect(typing.preferredNineKey == nil)
      typing.toggleCompact()
      #expect(typing.choices.first?.text == "我明天在公司开会")
      #expect(typing.compactPaths.first?.text == typing.preferredNineKey?.text)
      typing.clear()
      typing.type(KeypadIndex.code("wmmtzgsjm"), composing: true)
      typing.toggleCompact()
      #expect(typing.preferredNineKey?.text.hasPrefix("我明天") == true, "\(typing.choices)")
      typing.learnNineKeys = false
      #expect(typing.habitCount == 0 && defaults.data(forKey: TypingHabits.key) == nil)
    }
  }

  @Test func personalSearchAndCollisionWarnings() throws {
    var book = PersonalDictionary()
    let shop = PersonalTerm(text: "星河书屋", spelling: "xingheshuwu", shortcut: "xhsw", kind: .place)
    let park = PersonalTerm(
      text: "云海公园", spelling: "yunhaigongyuan", shortcut: "yiqw", kind: .place)
    try book.save(shop)
    try book.save(park)
    #expect(book.search("9479").count == 2)
    #expect(book.search("xing he") == [shop])
    #expect(book.search("946443") == [shop])
    #expect(book.conflicts(with: shop) == ["云海公园"])
    #expect(book.search("云海") == [park])
  }

  @Test func habitStorageIsBoundedAndLimitedToCurrentCandidates() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    var memory = TypingHabits(defaults: defaults)
    for n in 0..<300 {
      memory.record(String(n), compact: false, choice: "测试", filteredPath: nil, defaults: defaults)
    }
    memory.record("299", compact: false, choice: "测试", filteredPath: nil, defaults: defaults)
    let restored = TypingHabits(defaults: defaults)
    #expect(restored.count == 256)
    let item = Candidate(text: "测试", consumed: 3)
    #expect(restored.preferred("299", compact: false, among: [item], paths: []) == item)
    #expect(restored.preferred("299", compact: false, among: [], paths: []) == nil)
    #expect(restored.preferred("299", compact: true, among: [item], paths: []) == nil)
  }

  @MainActor @Test func confirmedCompactCorrectionTeachesOnlyTheOriginalCode() throws {
    try withSession { typing, _ in
      typing.learnNineKeys = true
      let raw = "966894754"
      for _ in 0..<2 {
        typing.clear()
        typing.type(raw, composing: true)
        typing.toggleCompact()
        let top = try #require(typing.choices.first)
        #expect(top.text == "我们明天在公司开会")
        typing.expandCompact(top, at: typing.revision)
        var parts = try #require(typing.sentence?.parts)
        let end = try #require(parts.firstIndex { $0.text == "开会" })
        parts[end].text = "集合"
        typing.confirmSentence(parts, at: typing.revision)
        #expect(typing.recent == "我们明天在公司集合")
      }
      typing.clear()
      typing.type(raw, composing: true)
      #expect(typing.preferredNineKey == nil)
      typing.toggleCompact()
      #expect(typing.preferredNineKey?.text == "我们明天在公司集合")
    }
  }

  @MainActor @Test func noExtendedRowIsClippedByTheCandidateBudget() throws {
    let data = Self.extended.data
    var largest = 0
    var start = 0
    var terms = 0
    var longest = ""
    for i in data.indices {
      if data[i] == 32 { terms += 1 }
      if data[i] == 10 {
        if terms + 1 > largest {
          largest = terms + 1
          longest = String(decoding: data[start..<i].prefix(while: { $0 != 9 }), as: UTF8.self)
        }
        start = i + 1
        terms = 0
      }
    }
    #expect(largest <= ExtendedLexicon.candidateLimit)
    let expected = Self.extended.matches(longest, limit: ExtendedLexicon.candidateLimit)
    #expect(expected.count == largest)
    try withSession { typing, _ in
      typing.type(longest, composing: true)
      let shown = Set(typing.choices.filter { $0.consumed == longest.count }.map(\.text))
      #expect(Set(expected.map(\.text)).isSubset(of: shown))
    }
  }

  @MainActor @Test func quickChangeOnlyReplacesItsSpanAndCanBeUndone() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      let raw = "676745945"
      typing.type(raw, composing: true)
      typing.toggleCompact()
      let change = try #require(typing.compactChanges.first { $0.text == "回来" })
      let version = typing.revision
      typing.replaceCompact(change, at: version - 1)
      #expect(typing.choices.first?.text == "你什么时候可以回家")
      let forged = CompactChange(original: change.original, replacement: [], target: change.target)
      typing.replaceCompact(forged, at: version)
      #expect(!typing.canUndoCompactChange)
      typing.replaceCompact(change, at: version)
      #expect(typing.pinyin == raw && host.isEmpty && typing.bestReading.hasSuffix("hl"))
      #expect(typing.choices.first?.text == "你什么时候可以回来")
      typing.undoCompactChange(at: version)
      #expect(typing.canUndoCompactChange)
      typing.undoCompactChange(at: typing.revision)
      #expect(!typing.canUndoCompactChange && typing.choices.first?.text == "你什么时候可以回家")
      typing.replaceCompact(change, at: typing.revision)
      typing.type("23", composing: true)
      #expect(typing.choices.first?.text == "你什么时候可以回来吃饭")
      let next = try #require(typing.compactChanges.first { $0.text == "出发" })
      typing.replaceCompact(next, at: typing.revision)
      #expect(typing.choices.first?.text == "你什么时候可以回来出发")
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.canUndoCompactChange && host.isEmpty)
      typing.space()
      #expect(host == "你什么时候可以回来吃饭" && !typing.canUndoCompactChange)
    }
  }

  @MainActor @Test func keepAndReleaseQuickChangesAcrossDraftEdits() throws {
    try withSession { typing, _ in
      typing.type("676745945", composing: true)
      typing.toggleCompact()
      let fix = try #require(typing.compactChanges.first { $0.text == "回来" })
      typing.replaceCompact(fix, at: typing.revision)
      let top = try #require(typing.choices.first)
      typing.expandCompact(top, at: typing.revision)
      typing.restoreCompact()
      #expect(typing.choices.first == top && typing.canUndoCompactChange)
      typing.moveInComposition(by: -typing.caret)
      typing.type("9", composing: true)
      typing.backspace()
      #expect(typing.canUndoCompactChange)
      typing.moveInComposition(by: typing.pinyin.count)
      #expect(typing.choices.first == top)
      typing.backspace()
      #expect(!typing.canUndoCompactChange)
      typing.type("5", composing: true)
      typing.replaceCompact(fix, at: typing.revision)
      typing.clear(restricted: true)
      #expect(typing.compactChanges.isEmpty && !typing.canUndoCompactChange)
    }
  }

  @MainActor @Test func literalLettersReplaceOrAppendOnlyOnMatchingKey() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.type("676745945", composing: true)
      typing.toggleCompact()
      #expect(typing.letterChoice(for: 1) == nil && typing.letterChoice(for: 10) == nil)
      let choice = try #require(typing.letterChoice(for: 5))
      #expect(choice.canReplace)
      for invalid in ["m", "l\n", "jk", "5", ""] {
        typing.specifyLetter(invalid, choice: choice, replacing: true)
        #expect(typing.pinyin == "676745945")
      }
      typing.moveInComposition(by: -1)
      typing.specifyLetter("l", choice: choice, replacing: true)
      #expect(typing.pinyin == "676745945")
      typing.moveInComposition(by: 1)
      typing.specifyLetter("l", choice: choice, replacing: true)
      #expect(typing.pinyin == "67674594l" && typing.caret == 9)
      #expect(!typing.compactChanges.contains { $0.original == "回来" })
      #expect(typing.choices.first?.text == "你什么时候可以回来")
      #expect(!typing.choices.contains { $0.text.hasSuffix("回家") })
      typing.specifyLetter("j", choice: choice, replacing: true)
      #expect(typing.pinyin == "67674594l" && host.isEmpty)
      typing.clear()
      typing.type("6", composing: true)
      let key = try #require(typing.letterChoice(for: 4))
      #expect(!key.canReplace)
      typing.specifyLetter("i", choice: key, replacing: true)
      #expect(typing.pinyin == "6")
      typing.specifyLetter("i", choice: key, replacing: false)
      #expect(typing.pinyin == "6i" && typing.choices.first?.text == "你")
      #expect(host.isEmpty)
    }
  }

  @MainActor @Test func literalReplacementIsAllowedAtTheInputLimit() throws {
    try withSession { typing, _ in
      typing.type(String(repeating: "64426", count: 32), composing: true)
      let last = try #require(typing.letterChoice(for: 6))
      typing.specifyLetter("o", choice: last, replacing: false)
      #expect(typing.pinyin.count == 160 && typing.pinyin.last == "6")
      typing.specifyLetter("o", choice: last, replacing: true)
      #expect(typing.pinyin.last == "o" && typing.caret == 160)
    }
  }

  @Test func quickChangesAllowResegmentationWithAStablePrefix() throws {
    let who = SentencePart(id: 0, spelling: "n", text: "你")
    let one = SentencePath(parts: [who, .init(id: 1, spelling: "znl", text: "在哪里")])
    let two = SentencePath(parts: [
      who, .init(id: 1, spelling: "z", text: "在"), .init(id: 2, spelling: "mk", text: "门口"),
    ])
    let options = CompactChange.options([one, two])
    #expect(options.first?.original == "在哪里" && options.first?.text == "在门口")
    #expect(CompactChange.options([one, one]).isEmpty)
    #expect(CompactChange.options([one, SentencePath(parts: [who])]).isEmpty)
  }

  @MainActor @Test func rankCompactQuestionsAndWorkPlans() throws {
    try withSession { typing, _ in
      for (roman, expected) in [
        ("nxzznl", "你现在在哪里"), ("wzzkhwdlxn", "我正在开会晚点联系你"), ("wmzmyqkdy", "我们周末一起看电影"),
      ] {
        for mask in [roman, KeypadIndex.code(roman)] {
          typing.clear()
          for c in mask {
            typing.type(String(c), composing: true)
            if typing.pinyin.count == 4 { typing.toggleCompact() }
          }
          #expect(typing.choices.first?.text == expected, "\(mask) \(typing.choices.prefix(2))")
        }
      }
    }
  }

  @MainActor @Test func sameCodeAlternativesKeepWordBoundariesAndExplicitLetters() throws {
    try withSession { typing, _ in
      let code = KeypadIndex.code("nkybwfgyjm")
      typing.type(code, composing: true)
      typing.toggleCompact()
      #expect(typing.choices.prefix(3).contains { $0.text == "你可以帮我发个邮件吗" })
      let swap = try #require(typing.compactChanges.first { $0.text == "邮件" })
      typing.replaceCompact(swap, at: typing.revision)
      #expect(typing.choices.first?.text == "你可以帮我发个邮件吗")
      #expect(!typing.choices.contains { $0.text.contains("文件") })
      typing.clear()
      typing.type(String(code.dropLast(3)) + "wj" + "6", composing: true)
      typing.toggleCompact()
      #expect(!typing.choices.contains { $0.text.contains("邮件") })
    }
  }

  @MainActor @Test func replaceJustTheChangedSuffixAndUndoIncorrectLearning() throws {
    try withSession { typing, defaults in
      var host = "前文🙂"
      var deletes = 0
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.insert = { host += $0 }
      typing.delete = {
        deletes += 1
        host.removeLast()
      }
      typing.learnNineKeys = true
      let raw = "676745945"
      for _ in 0..<2 {
        typing.clear()
        typing.type(raw, composing: true)
        typing.toggleCompact()
        typing.select(try #require(typing.choices.first))
        let receipt = try #require(typing.review)
        let choice = try #require(receipt.alternatives.first { $0.text == "你什么时候可以回来" })
        #expect(
          typing.revise(Candidate(text: "伪造", consumed: raw.count), at: receipt.revision) == .stale)
        #expect(typing.revise(choice, at: receipt.revision - 1) == .stale)
        #expect(typing.revise(choice, at: receipt.revision) == .applied)
        #expect(typing.revise(choice, at: receipt.revision) == .stale)
        #expect(typing.recent == "你什么时候可以回来")
      }
      #expect(host == "前文🙂你什么时候可以回来你什么时候可以回来" && deletes == 2)
      #expect(TypingHabits(defaults: defaults).count == 1)
      typing.clear()
      typing.type(raw, composing: true)
      typing.toggleCompact()
      #expect(typing.preferredNineKey?.text == "你什么时候可以回来")
    }
  }

  @MainActor @Test func withdrawRestoresCompactCaretAndPriorRanking() throws {
    try withSession { typing, defaults in
      var host = ""
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.learnNineKeys = true
      typing.type("hello", composing: false)
      typing.type("966894754", composing: true)
      typing.toggleCompact()
      typing.moveInComposition(by: -2)
      typing.select(try #require(typing.choices.first))
      #expect(host == "hello 我们明天在公司开会" && typing.habitCount == 1)
      #expect(typing.revise(nil, at: typing.revision) == .applied)
      #expect(host == "hello" && typing.recent == "hello")
      #expect(typing.compactMode && typing.caret == 7 && typing.pinyin == "966894754")
      #expect(typing.habitCount == 0 && defaults.data(forKey: TypingHabits.key) == nil)
    }
  }

  @MainActor @Test func reviewRejectsForeignAndExpiredHostEdits() throws {
    try withSession { typing, _ in
      var host = ""
      var atEnd = true
      typing.insert = { host += $0 }
      typing.endContextLength = { atEnd ? host.utf16.count : nil }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.delete = { Issue.record("Unexpected deletion") }
      for scenario in 0..<7 {
        typing.clear()
        atEnd = true
        host = ""
        typing.type("nihao", composing: true)
        typing.space()
        let review = try #require(typing.review)
        switch scenario {
        case 0: host = "别处你好"
        case 1: host = "别处"
        case 2: atEnd = false
        case 3: typing.expireReview(at: review.revision)
        case 4: typing.clear(restricted: true)
        case 5: typing.type("a", composing: true)
        default: typing.paused = true
        }
        #expect(typing.revise(nil, at: review.revision) == .stale)
        #expect(typing.review == nil)
        typing.paused = false
        typing.clear(restricted: false)
      }
    }
  }

  @MainActor @Test func interruptedHostStopsBeforeSecondDeletion() throws {
    try withSession { typing, _ in
      var host = ""
      var count = 0
      typing.insert = { host += $0 }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.delete = {
        count += 1
        host = "另一个输入框"
      }
      typing.type("mingtian", composing: true)
      typing.space()
      #expect(typing.revise(nil, at: typing.revision) == .interrupted)
      #expect(count == 1 && host == "另一个输入框" && typing.review == nil)
    }
  }

  @MainActor @Test func onlyCompleteNonPrivateChineseCandidatesCanBeReviewed() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      var book = PersonalDictionary()
      try book.save(
        PersonalTerm(text: "星河书屋", spelling: "xingheshuwu", shortcut: "xhsw", kind: .place))
      typing.reloadTerms(book)
      typing.type("9479", composing: true)
      typing.space()
      #expect(typing.review == nil)
      typing.type("64426", composing: true)
      typing.select(try #require(typing.choices.first { $0.text == "你" }))
      #expect(typing.review == nil)
      typing.clear()
      typing.type("hello", composing: true)
      typing.select(try #require(typing.choices.first { $0.text == "hello" }))
      #expect(typing.review == nil)
      typing.paused = true
      typing.type("nihao", composing: true)
      typing.space()
      #expect(typing.review == nil)
    }
  }

  @MainActor @Test func learnAnInteriorChoiceAcrossDifferentSentencesAndForgetIt() throws {
    try withSession { typing, defaults in
      typing.learnNineKeys = true
      @MainActor func begin(_ spelling: String) {
        typing.clear()
        typing.type(KeypadIndex.code(spelling), composing: true)
        typing.toggleCompact()
      }
      for _ in 0..<2 {
        begin("qnfgyjgt")
        #expect(typing.preferredNineKey == nil)
        begin("nkybwfgyjm")
        let word = try #require(typing.compactShortcuts.first { $0.text == "邮件" })
        typing.replaceCompact(word, at: typing.revision)
        #expect(typing.choices.first?.text == "你可以帮我发个邮件吗")
        typing.select(try #require(typing.choices.first))
      }
      let saved = String(
        decoding: try #require(defaults.data(forKey: TypingHabits.key)), as: UTF8.self)
      #expect(!saved.contains("邮件") && !saved.contains("发个"))
      begin("qnfgyjgt")
      #expect(typing.preferredNineKey?.text == "请你发个邮件给他")
      #expect(typing.compactPaths.first?.text == typing.preferredNineKey?.text)
      #expect(typing.compactShortcuts.map(\.text) == ["文件", "她"])
      #expect(typing.compactPaths.map(\.text) == typing.choices.map(\.text))
      let original = typing.revision
      typing.forgetCurrentCode(at: original - 1)
      #expect(typing.preferredNineKey != nil)
      typing.forgetCurrentCode(at: original)
      #expect(typing.preferredNineKey == nil)
      #expect(typing.choices.first?.text == "请你发个文件给他")
      begin("nkybwfgyjm")
      #expect(typing.preferredNineKey?.text == "你可以帮我发个邮件吗")
      typing.learnNineKeys = false
      #expect(typing.habitCount == 0)
    }
  }

  @MainActor @Test func automaticSelectionDoesNotTeachAnInteriorChange() throws {
    try withSession { typing, _ in
      typing.learnNineKeys = true
      for _ in 0..<2 {
        typing.clear()
        typing.type("6592934956", composing: true)
        typing.toggleCompact()
        let change = try #require(typing.compactChanges.first { $0.text == "邮件" })
        typing.replaceCompact(change, at: typing.revision)
        typing.space()
      }
      #expect(typing.habitCount == 0)
    }
  }

  @MainActor @Test func reselectRollsBackLocalCorrections() throws {
    try withSession { typing, _ in
      var host = ""
      typing.insert = { host += $0 }
      typing.delete = { host.removeLast() }
      typing.endContextLength = { host.utf16.count }
      typing.matchesHost = { host.hasSuffix($0) }
      typing.learnNineKeys = true
      typing.type("6592934956", composing: true)
      typing.toggleCompact()
      let alternate = try #require(typing.choices.first { $0.text == "你可以帮我发个邮件吗" })
      typing.select(alternate)
      #expect(typing.habitCount == 2)
      #expect(typing.revise(nil, at: typing.revision) == .applied)
      #expect(typing.habitCount == 0 && typing.compactMode && host.isEmpty)
      typing.space()
      #expect(typing.habitCount == 0)
      #expect(typing.revise(alternate, at: typing.revision) == .applied)
      #expect(typing.habitCount == 2 && host == alternate.text)
    }
  }

  @Test func localPreferencesRequireTheSameContextAndNeverTransferPeopleOrTimes() throws {
    typealias Preference = TypingHabits.WordPreference
    func pair(_ left: String, _ word: String, _ key: String) -> SentencePath {
      .init(parts: [
        .init(id: 0, spelling: "fg", text: left), .init(id: 2, spelling: key, text: word),
      ])
    }
    let a = pair("发个", "文件", "wj")
    let b = pair("发个", "邮件", "yj")
    let learned = try #require(Preference.correction(from: a, to: b))
    #expect(learned != Preference.word(1, in: pair("查看", "邮件", "yj")))
    #expect(Preference.correction(from: pair("可以", "回家", "hj"), to: pair("可以", "回来", "hl")) == nil)
    #expect(Preference.correction(from: a, to: pair("查看", "邮件", "yj")) == nil)
    #expect(Preference.correction(from: pair("发给", "他", "t"), to: pair("发给", "她", "t")) == nil)
    #expect(Preference.correction(from: pair("下午", "三点", "sd"), to: pair("下午", "四点", "sd")) == nil)
    #expect(Preference.correction(from: pair("今天", "早上", "zs"), to: pair("今天", "晚上", "ws")) == nil)
  }

  @MainActor @Test func independentShortcutsFollowSentenceOrderAndUndoSeparately() throws {
    try withSession { typing, _ in
      typing.type("76349548", composing: true)
      typing.toggleCompact()
      #expect(typing.compactShortcuts.map(\.original) == ["文件", "他"])
      let old = typing.revision
      let file = try #require(typing.compactShortcuts.first)
      typing.replaceCompact(file, at: old)
      #expect(typing.choices.first?.text == "请你发个邮件给他")
      let recipient = try #require(typing.compactShortcuts.first { $0.text == "她" })
      typing.replaceCompact(recipient, at: old)
      #expect(typing.choices.first?.text == "请你发个邮件给他")
      typing.replaceCompact(recipient, at: typing.revision)
      #expect(typing.choices.first?.text == "请你发个邮件给她")
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first?.text == "请你发个邮件给他")
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first?.text == "请你发个文件给他")
      #expect(typing.recent.isEmpty)
      typing.expandCompact(try #require(typing.choices.first), at: typing.revision)
      let focus = typing.sentence?.parts.filter { typing.ambiguousPositions.contains($0.id) }
      #expect(focus?.map(\.text) == ["文件", "他"])
      typing.restoreCompact()
      #expect(typing.pinyin == "76349548")
    }
  }

  @MainActor @Test func placeAndTimeBoundariesSurviveIncrementalCompactTyping() throws {
    try withSession { typing, _ in
      for (key, expected) in [
        ("wmmtxwzgsjm", "我们明天下午在公司见面"), ("wozaijichangdn", "我在机场等你"),
        ("nmtshangwujdyk", "你明天上午几点有空"),
      ] {
        typing.clear()
        for digit in KeypadIndex.code(key) {
          typing.type(String(digit), composing: true)
          if typing.pinyin.count == 4 { typing.toggleCompact() }
        }
        #expect(typing.choices.first?.text == expected, "\(key) \(typing.choices.prefix(2))")
      }
    }
  }

  @MainActor @Test func travelAndMealRemainInterchangeableAfterWholeSentenceRanking() throws {
    try withSession { typing, _ in
      for (key, text, alternative) in [
        ("nmtjdkycf", "你明天几点可以出发", "吃饭"),
        ("nishenmeshihoukydhz", "你什么时候可以到广州", "杭州"),
        ("wozaixxdengni", "我在医院等你", "学校"),
      ] {
        typing.clear()
        let digits = KeypadIndex.code(key)
        for digit in digits {
          typing.type(String(digit), composing: true)
          if typing.pinyin.count == 4 { typing.toggleCompact() }
        }
        #expect(typing.choices.first?.text == text)
        let change = try #require(typing.compactChanges.first { $0.text == alternative })
        typing.replaceCompact(change, at: typing.revision)
        #expect(typing.choices.first?.text == change.target && typing.pinyin == digits)
        typing.undoCompactChange(at: typing.revision)
        #expect(typing.choices.first?.text == text)
        #expect(Conversation.habitGroup(alternative) == nil)
      }
    }
  }

  @MainActor @Test func chooseACompactPronounWithoutRetypingTheEnding() throws {
    try withSession { typing, _ in
      let raw = "takwhzgwhdh"
      typing.type(raw, composing: true)
      let original = try #require(typing.choices.first)
      #expect(original.text == "他开完会再给我回电话")
      let swap = try #require(typing.compactShortcuts.first { $0.text == "她" })
      typing.replaceCompact(swap, at: typing.revision)
      #expect(typing.choices.first?.text == "她开完会再给我回电话")
      #expect(typing.pinyin == raw && typing.recent.isEmpty)
      typing.undoCompactChange(at: typing.revision)
      #expect(typing.choices.first == original)
      typing.clear()
      let digits = KeypadIndex.code("woxiabanhzgnhdh")
      typing.type(digits, composing: true)
      typing.toggleCompact()
      let singular = try #require(typing.compactLeads.first { $0.text == "我" })
      let plural = try #require(typing.compactLeads.first { $0.text == "我们" })
      typing.chooseCompactLead(singular, at: typing.revision)
      #expect(typing.choices.first?.text == "我下班后再给你回电话")
      typing.chooseCompactLead(plural, at: typing.revision)
      #expect(typing.choices.first?.text == "我们下班后再给你回电话")
      #expect(typing.recent.isEmpty && typing.pinyin == digits)
    }
  }

  @Test func openingVariantsCoverOnlyTheSameKeysAndNeverOverrideLocks() throws {
    let model = Conversation(
      tsv: String(decoding: Self.resource("Keyboard/Context.tsv"), as: UTF8.self)
    ).compactModel()
    let path = SentencePath(parts: [
      SentencePart(id: 0, spelling: "wm", text: "我们"),
      SentencePart(id: 2, spelling: "mt", text: "明天"),
      SentencePart(id: 4, spelling: "jm", text: "见面"),
    ])
    let code = KeypadIndex.code("wmmtjm")
    let results = model.diversifyCompact([path], mask: code, pinned: [:])
    #expect(results.first?.text == path.text)
    #expect(results.contains { $0.text == "我明天见面" && $0.consumed == code.count })
    for mask in ["wmmtjm", "wm" + String(code.dropFirst(2))] {
      #expect(
        !model.diversifyCompact([path], mask: mask, pinned: [:]).contains { $0.text == "我明天见面" })
    }
    let locked = model.diversifyCompact(
      [path], mask: code, pinned: [0: .init(text: "我们", spelling: "wm", tag: "who")])
    #expect(!locked.contains { $0.text == "我明天见面" })
  }
}
