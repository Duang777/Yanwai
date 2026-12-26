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
    case selection = "自选重点"
  }

  let original: String
  let translated: String
  let focus: String
  let meaning: String?
  let reading: String?
  let kind: Kind
  // Legacy cards used the first substring match. Keep that interpretation if the offset is absent.
  var focusOffset: Int? = nil

  var span: FocusSpan? {
    let start: Int
    if let focusOffset {
      guard focusOffset >= 0, focusOffset <= translated.count,
        focus.count <= translated.count - focusOffset,
        translated.dropFirst(focusOffset).prefix(focus.count) == focus[...]
      else { return nil }
      start = focusOffset
    } else {
      guard let range = translated.range(of: focus) else { return nil }
      start = translated.distance(from: translated.startIndex, to: range.lowerBound)
    }
    return FocusSpan(start: start, text: focus)
  }

  var valid: Bool {
    !original.isEmpty && !translated.isEmpty && !focus.isEmpty && span != nil
      && original.count <= 300 && translated.count <= 1200
  }

  func parts() -> (String, String, String) {
    guard let span else { return ("", translated, "") }
    return (String(translated.prefix(span.start)), focus, String(translated.dropFirst(span.end)))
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
    if let personal, personalTarget == .en {
      if personal.focus.contains(where: \.isWhitespace) { return "逐词读音" }
      return personal.kind == .word ? "美音参考" : "重点词读音"
    }
    return personalTarget?.readingLabel ?? ""
  }
}
