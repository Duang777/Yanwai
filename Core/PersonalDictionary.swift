import Foundation

struct PersonalTerm: Codable, Equatable, Identifiable, Sendable {
  enum Kind: String, Codable, CaseIterable {
    case person = "人名"
    case place = "地点"
    case expression = "常用词"
    var tag: String {
      switch self {
      case .person: "person"
      case .place: "place"
      case .expression: "object"
      }
    }
  }

  let id: UUID
  let text: String
  let spelling: String
  let shortcut: String
  let kind: Kind

  init(id: UUID = UUID(), text: String, spelling: String, shortcut: String, kind: Kind) {
    self.id = id
    self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    self.spelling = Self.clean(spelling)
    self.shortcut = Self.clean(shortcut)
    self.kind = kind
  }

  static func clean(_ value: String) -> String {
    value.lowercased().replacingOccurrences(of: "ü", with: "v").filter { !$0.isWhitespace }
  }

  private static let readings: [String: String] = {
    guard let url = Bundle.main.url(forResource: "Readings", withExtension: "tsv"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return [:] }
    var result = [String: String]()
    for line in text.split(separator: "\n") {
      let fields = line.split(separator: "\t")
      if fields.count == 2 { result[String(fields[0])] = String(fields[1]) }
    }
    return result
  }()

  static func suggested(_ text: String, kind: Kind = .expression) -> Self {
    guard text.count <= 24 else { return Self(text: text, spelling: "", shortcut: "", kind: kind) }
    let roman = readings[text] ?? text.applyingTransform(.mandarinToLatin, reverse: false) ?? ""
    let plain = roman.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
      .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    let tokens = plain.split(whereSeparator: \.isWhitespace)
    let initials = tokens.compactMap(\.first)
    return Self(
      text: text, spelling: plain,
      shortcut: (2...12).contains(initials.count) ? String(initials) : "", kind: kind)
  }

  var valid: Bool {
    (2...24).contains(text.count) && text.isSingleLineInput
      && text.allSatisfy { $0.isLetter || $0 == " " || $0 == "-" }
      && text.contains(where: \.isLetter) && (2...48).contains(spelling.utf8.count)
      && (shortcut.isEmpty || (2...12).contains(shortcut.utf8.count))
      && (spelling + shortcut).utf8.allSatisfy { (97...122).contains($0) }
  }
}

struct PersonalDictionary: Equatable, Sendable {
  static let limit = 500
  private(set) var entries = [PersonalTerm]()
  private var codes = [String: [String]]()
  enum Failure: LocalizedError {
    case invalid, duplicate, full, changed, unavailable
    var errorDescription: String? {
      switch self {
      case .invalid: "请填写 2 至 24 个字的词条和 2 至 48 个字母的全拼。短码可留空或填 2 至 12 个字母。"
      case .duplicate: "这个词条和读音已经保存。"
      case .full: "词库已满，请先删除不用的词条。"
      case .changed: "词库有变化，请重新打开后再试。"
      case .unavailable: "本机词库暂时不可用，请稍后重试。"
      }
    }
  }

  init() {}

  init(data: Data) throws {
    let saved = try JSONDecoder().decode([PersonalTerm].self, from: data)
    guard saved.count <= Self.limit, Set(saved.map(\.id)).count == saved.count,
      saved.allSatisfy(\.valid)
    else { throw Failure.invalid }
    entries = saved
    rebuild()
  }

  mutating func save(_ entry: PersonalTerm) throws {
    guard entry.valid else { throw Failure.invalid }
    guard
      !entries.contains(where: {
        $0.id != entry.id && $0.text == entry.text && $0.spelling == entry.spelling
      })
    else { throw Failure.duplicate }
    guard entries.count < Self.limit || entries.contains(where: { $0.id == entry.id }) else {
      throw Failure.full
    }
    entries.removeAll { $0.id == entry.id }
    entries.insert(entry, at: 0)
    rebuild()
  }

  mutating func remove(_ id: UUID) {
    entries.removeAll { $0.id == id }
    rebuild()
  }

  private mutating func rebuild() {
    codes = [:]
    for entry in entries {
      for code in [entry.spelling, entry.shortcut] where !code.isEmpty {
        for key in [code, KeypadIndex.code(code)] where codes[key]?.contains(entry.text) != true {
          codes[key, default: []].append(entry.text)
        }
      }
    }
  }

  func matches(_ code: String) -> [String] { codes[code] ?? [] }

  func search(_ value: String) -> [PersonalTerm] {
    let key = PersonalTerm.clean(value)
    guard !key.isEmpty else { return entries }
    let digits = key.utf8.allSatisfy { (50...57).contains($0) }
    return entries.filter { entry in
      if digits {
        return KeypadIndex.code(entry.spelling).contains(key)
          || KeypadIndex.code(entry.shortcut).contains(key)
      }
      return entry.text.localizedCaseInsensitiveContains(
        value.trimmingCharacters(in: .whitespacesAndNewlines)) || entry.spelling.contains(key)
        || entry.shortcut.contains(key)
    }
  }

  func conflicts(with entry: PersonalTerm) -> [String] {
    guard !entry.shortcut.isEmpty else { return [] }
    let digits = KeypadIndex.code(entry.shortcut)
    return entries.filter {
      $0.id != entry.id
        && (KeypadIndex.code($0.shortcut) == digits || KeypadIndex.code($0.spelling) == digits)
    }.map(\.text)
  }

  func augmentCompact(_ base: Conversation) -> Conversation {
    var model = base
    for term in entries.reversed()
    where term.spelling.count <= 20 && term.text.allSatisfy(MixedInput.isHan) {
      // A user can give an existing term a new short code without changing
      // how an existing dictionary reading expands in the sentence editor.
      if let canonical = model.primaryReading[term.text], canonical != term.spelling { continue }
      model.primaryReading[term.text] = term.spelling
      let tag = model.classes[term.text] ?? term.kind.tag
      model.classes[term.text] = tag
      for form in [term.spelling, term.shortcut] where !form.isEmpty {
        let token = Conversation.Word(text: term.text, spelling: form, tag: tag)
        guard model.readings[form]?.contains(token) != true else { continue }
        model.readings[form, default: []].insert(token, at: 0)
        model.digits[KeypadIndex.code(form), default: []].insert(token, at: 0)
      }
    }
    return model
  }

  func augment(_ base: Conversation) -> Conversation {
    var model = base
    for term in entries.reversed()
    where term.spelling.count <= 20 && term.text.allSatisfy(MixedInput.isHan) {
      let token = Conversation.Word(text: term.text, spelling: term.spelling, tag: term.kind.tag)
      model.readings[term.spelling, default: []].insert(token, at: 0)
      model.digits[KeypadIndex.code(term.spelling), default: []].insert(token, at: 0)
      model.classes[term.text] = token.tag
    }
    return model
  }
}
