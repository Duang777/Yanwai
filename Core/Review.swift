import Foundation

enum PracticeMode: String, CaseIterable, Identifiable {
  case adaptive = "智能"
  case choice = "选词"
  case spelling = "拼写"
  case listening = "听写"
  case assembly = "拼句"

  var id: Self { self }
  var instruction: String {
    switch self {
    case .adaptive: "按掌握程度练习"
    case .choice: "选出缺少的部分"
    case .spelling: "补全重点表达"
    case .listening: "听一句，写出整句"
    case .assembly: "把词块排回原句"
    }
  }
}

enum AnswerOutcome: String, Codable {
  case correct, missed, revealed
}

struct ReviewHistory: Codable, Equatable {
  var correct = 0
  var missed = 0
  var revealed = 0
  var last: AnswerOutcome?
  var lastDate: Date?

  mutating func record(_ outcome: AnswerOutcome, at date: Date) {
    switch outcome {
    case .correct: correct += 1
    case .missed: missed += 1
    case .revealed: revealed += 1
    }
    last = outcome
    lastDate = date
  }
}

extension Card {
  var needsWork: Bool {
    guard let history else { return false }
    return successes == 0 && (history.missed > 0 || history.revealed > 0)
  }

  var status: String {
    if needsWork { return "待巩固" }
    if successes >= 3 { return "已熟悉" }
    return successes > 0 ? "复习中" : "新收藏"
  }

  func shouldPrompt(at now: Date) -> Bool { due <= now }

  /// Early practice can repair a mistake but can't advance multiple spacing levels in one sitting.
  mutating func record(_ outcome: AnswerOutcome, at now: Date) {
    let dueNow = shouldPrompt(at: now)
    var log = history ?? ReviewHistory()
    log.record(outcome, at: now)
    history = log
    if outcome == .correct && !dueNow { return }
    review(recalled: outcome == .correct, now: now)
  }

  static func prioritized(_ cards: [Card], at now: Date) -> [Card] {
    cards.enumerated().sorted { left, right in
      let a = left.element
      let b = right.element
      let aDue = a.shouldPrompt(at: now)
      let bDue = b.shouldPrompt(at: now)
      if aDue != bDue { return aDue }
      if a.needsWork != b.needsWork { return a.needsWork }
      if a.due != b.due { return a.due < b.due }
      return left.offset < right.offset
    }.map(\.element)
  }
}

enum WrittenAnswer {
  // Preserve word boundaries and accents; ignore case, punctuation, spacing and full-width input.
  static func comparable(_ text: String) -> String {
    let folded = text.folding(
      options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    let letters: [Character] = folded.compactMap { c in
      if c == "’" || c == "'" { return nil }
      return c.isPunctuation ? " " : c
    }
    return String(letters).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func hint(for answer: String, expected: String, language: Language) -> String? {
    func tokens(_ text: String) -> [String] {
      let normalized = comparable(text)
      if language == .en || language == .ko {
        return normalized.split(separator: " ").map(String.init)
      }
      return normalized.filter { !$0.isWhitespace }.map(String.init)
    }
    let typed = tokens(answer)
    let goal = tokens(expected)
    guard typed != goal else { return nil }
    let prefix = zip(typed, goal).prefix { $0 == $1 }.count
    if typed.count == 1 && goal.count == 1 {
      let letters = zip(typed[0], goal[0]).prefix { $0 == $1 }.count
      return "从第\(letters + 1)个字符开始检查拼写。"
    }
    let unit = language == .en || language == .ko ? "个词" : "个字"
    if prefix == typed.count { return "前面都对，还少 \(goal.count - prefix) \(unit)。" }
    if prefix == goal.count { return "末尾多了 \(typed.count - prefix) \(unit)。" }
    return "从第 \(prefix + 1) \(unit)开始检查，再试一次。"
  }
}

/// A round is a snapshot. A retry within one question must never overwrite a first miss.
struct PracticeRound: Identifiable {
  static let adaptiveLimit = 5
  let id = UUID()
  let cards: [Card]
  let mode: PracticeMode
  private(set) var index = 0
  private(set) var results: [AnswerOutcome] = []

  var current: Card? { cards.indices.contains(index) ? cards[index] : nil }
  var questionMode: PracticeMode {
    mode == .adaptive ? current?.suggestedMode ?? .choice : mode
  }
  var correct: Int { results.filter { $0 == .correct }.count }
  var revealed: Int { results.filter { $0 == .revealed }.count }
  var missed: Int { results.filter { $0 == .missed }.count }
  var retry: [Card] {
    zip(cards, results).compactMap { card, result in result == .correct ? nil : card }
  }

  mutating func recordFirst(_ outcome: AnswerOutcome, for id: String) -> Bool {
    guard let current, current.id == id, results.count == index else { return false }
    results.append(outcome)
    return true
  }

  mutating func advance() {
    guard current != nil, results.count > index else { return }
    index += 1
  }

  init(cards: [Card], mode: PracticeMode) {
    self.cards = mode == .adaptive ? Array(cards.prefix(Self.adaptiveLimit)) : cards
    self.mode = mode
  }
}
