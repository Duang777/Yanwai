import Foundation

enum CoachingDepth: String, CaseIterable {
  case guided = "讲简单点"
  case standard = "日常用法"
  case challenge = "进阶辨析"

  var instruction: String {
    switch self {
    case .guided: "\n用短句和高频词。tip 用简单中文拆解重点，不用术语。例句只改变一个场景要素。"
    case .standard: ""
    case .challenge: "\n解释一个常见误用或语用差异，例句迁移到新情境，保留相同重点短语。"
    }
  }
}

/// Recommendations describe practice on saved material, never a proficiency certificate.
struct StudyProfile {
  let reviewed: Int
  let weak: Int
  let familiar: Int

  init(cards: [Card], from: Language, to: Language) {
    let samples = cards.filter {
      $0.from == from && $0.to == to && ($0.history?.last != nil || $0.successes > 0)
    }
    reviewed = samples.count
    weak = samples.filter(\.needsWork).count
    familiar = samples.filter { $0.successes >= 3 }.count
  }

  func depth(for card: Card? = nil) -> CoachingDepth {
    if let card {
      if card.needsWork { return .guided }
      if card.successes >= 3 { return .challenge }
    }
    guard reviewed >= 3 else { return .standard }
    if weak * 2 >= reviewed { return .guided }
    if familiar * 3 >= reviewed * 2 && weak == 0 { return .challenge }
    return .standard
  }
}

extension Card {
  var suggestedMode: PracticeMode {
    if needsWork || successes == 0 { return .choice }
    // Reconstruct without requiring a separate target-language keyboard.
    let canAssemble = lesson?.allowsSelection(in: to) == true
    if canAssemble && (successes == 1 || to == .ja || to == .ko) { return .assembly }
    if successes < 3 || personal?.kind == .word { return .spelling }
    return .listening
  }

  var practiceReason: String {
    if needsWork { return "上次需要提示，先从选项中认出重点。" }
    if successes == 0 { return "第一次练习，先认出重点。" }
    switch suggestedMode {
    case .assembly: return "已经认得重点，试着把它放回原句。"
    case .spelling: return "试试不看选项，自己写出重点。"
    case .listening: return "已经多次答对，挑战听写整句。"
    default: return ""
    }
  }

  /// Surface only a due match in the current direction. Never inject unrelated saved text.
  static func dueMatch(_ items: [Lesson], cards: [Card], from: Language, to: Language, at now: Date)
    -> Lesson?
  {
    let ids = Set(items.map(\.id))
    let due = cards.filter {
      $0.from == from && $0.to == to && ids.contains($0.lessonID) && $0.due <= now
    }
    guard let first = prioritized(due, at: now).first else { return nil }
    return items.first { $0.id == first.lessonID }
  }
}
