import Foundation

/// Offsets count extended grapheme clusters in the original translation, including punctuation.
/// Storing a position lets two occurrences of the same text have independent review schedules.
struct FocusSpan: Equatable, Hashable {
  let start: Int
  let text: String
  var end: Int { start + text.count }
}

struct FocusText {
  struct Token: Identifiable, Equatable {
    let span: FocusSpan
    let id: Int
    var text: String { span.text }
  }

  let tokens: [Token]
  private let characters: [Character]

  init(_ text: String, language: Language) {
    let chars = Array(text)
    characters = chars
    var result = [Token]()
    var index = 0
    func isUnit(_ c: Character) -> Bool {
      guard language == .zh || language == .ja || language == .ko,
        let code = c.unicodeScalars.first?.value
      else { return false }
      return (0x3040...0x30FF).contains(code) || (0x3400...0x9FFF).contains(code)
        || (0xAC00...0xD7A3).contains(code) || (0x20000...0x323AF).contains(code)
    }
    while index < chars.count {
      let first = index
      let char = chars[index]
      index += 1
      guard char.isLetter || char.isNumber else { continue }
      if !isUnit(char) {
        while index < chars.count && !isUnit(chars[index]) {
          let current = chars[index]
          if current.isNumber || current.isLetter {
            index += 1
          } else if "'’‐-".contains(current), index + 1 < chars.count, chars[index + 1].isLetter,
            !isUnit(chars[index + 1])
          {
            index += 1
          } else {
            break
          }
        }
      }
      let span = FocusSpan(start: first, text: String(chars[first..<index]))
      result.append(Token(span: span, id: result.count))
    }
    tokens = result
  }

  func span(from first: Int, through last: Int) -> FocusSpan? {
    guard tokens.indices.contains(first), tokens.indices.contains(last) else { return nil }
    let start = tokens[min(first, last)].span.start
    let end = tokens[max(first, last)].span.end
    return FocusSpan(start: start, text: String(characters[start..<end]))
  }

  func firstSpan(for value: String) -> FocusSpan? {
    guard !value.isEmpty else { return nil }
    let length = value.count
    for token in tokens {
      let start = token.span.start
      let end = start + length
      guard end <= characters.count, characters[start] == value.first,
        characters[start..<end].elementsEqual(value),
        tokens.contains(where: { $0.span.end == end })
      else { continue }
      return FocusSpan(start: start, text: value)
    }
    return nil
  }

  func contains(_ span: FocusSpan) -> Bool {
    guard let first = tokens.first(where: { $0.span.start == span.start }),
      let last = tokens.first(where: { $0.span.end == span.end })
    else { return false }
    return self.span(from: first.id, through: last.id) == span
  }
}

struct FocusSelection {
  let sentence: FocusText
  private(set) var range: ClosedRange<Int>?
  private(set) var anchor: Int?

  init(sentence: FocusText, current: FocusSpan?) {
    self.sentence = sentence
    if let current,
      let first = sentence.tokens.first(where: { $0.span.start == current.start }),
      let last = sentence.tokens.first(where: { $0.span.end == current.end }),
      first.id <= last.id
    {
      range = first.id...last.id
    }
  }

  var selected: FocusSpan? {
    guard let range else { return nil }
    return sentence.span(from: range.lowerBound, through: range.upperBound)
  }

  mutating func tap(_ index: Int) {
    guard sentence.tokens.indices.contains(index) else { return }
    if let first = anchor {
      range = min(first, index)...max(first, index)
      anchor = nil
    } else {
      anchor = index
      range = index...index
    }
  }
}

extension Lesson {
  func span(in language: Language) -> FocusSpan {
    let (prefix, focus, _) = segments(language)
    return FocusSpan(start: prefix.count, text: focus)
  }

  func allowsSelection(in language: Language) -> Bool {
    personal?.kind != .word && FocusText(text(language), language: language).tokens.count > 1
  }
}
