import Foundation

/// Only constructed from a translation, an explicit pair or an individual dictionary entry.
/// Word cards never contain the surrounding draft.
struct PersonalLesson: Codable, Equatable {
  enum Kind: String, Codable {
    case ai = "AI 翻译"
    case system = "系统译文"
    case pattern = "离线句型"
    case word = "词义"
    case edited = "自填译文"
  }

  let original: String
  let translated: String
  let focus: String
  let meaning: String?
  let reading: String?
  let kind: Kind

  var valid: Bool {
    !original.isEmpty && !translated.isEmpty && !focus.isEmpty && translated.contains(focus)
      && original.count <= 300 && translated.count <= 1200
  }

  func parts() -> (String, String, String) {
    guard let range = translated.range(of: focus) else { return ("", translated, "") }
    return (
      String(translated[..<range.lowerBound]), focus,
      String(translated[range.upperBound...])
    )
  }
}

struct LearningRequest: Equatable {
  let text: String
  let source, target: Language
  init(_ text: String, from: Language, to: Language) {
    self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    source = from
    target = to
  }
}

extension Lesson {
  init(personal: PersonalLesson, from: Language, to: Language, id: String = UUID().uuidString) {
    self.id = id
    self.personal = personal
    personalTarget = to
    intent = personal.kind == .word ? personal.original : personal.focus
    func text(_ lang: Language) -> String {
      lang == from ? personal.original : lang == to ? personal.translated : ""
    }
    chinese = text(.zh)
    english = text(.en)
    japanese = text(.ja)
    korean = text(.ko)
    if personal.kind == .word {
      note = "「\(personal.original)」的常见词义。换个语境时，含义可能不同。"
    } else if let meaning = personal.meaning {
      note = "\(personal.focus) · \(meaning)　听一遍，再把这个词放回原句。"
    } else {
      note = "先听整句，再试着用「\(personal.focus)」复述。"
    }
  }

  var readingTitle: String {
    if let personal, personalTarget == .en { return personal.kind == .word ? "美音参考" : "重点词读音" }
    return personalTarget?.readingLabel ?? ""
  }
}
