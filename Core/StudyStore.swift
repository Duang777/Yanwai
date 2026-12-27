import Foundation
import Observation

@MainActor @Observable
final class StudyStore {
  private let defaults: UserDefaults
  private var targets: [String: String]
  var source: Language {
    didSet { defaults.set(source.rawValue, forKey: "source") }
  }
  var target: Language {
    get {
      guard let language = Language(rawValue: targets[source.rawValue] ?? ""), language != source
      else { return source.other }
      return language
    }
    set {
      guard newValue != source else { return }
      targets[source.rawValue] = newValue.rawValue
      defaults.set(targets, forKey: "targets")
    }
  }
  private(set) var cards: [Card] {
    didSet {
      if let encoded = try? JSONEncoder().encode(cards) { defaults.set(encoded, forKey: "cards") }
    }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    source = defaults.string(forKey: "source") == Language.en.id ? .en : .zh
    targets = defaults.dictionary(forKey: "targets") as? [String: String] ?? [:]
    guard let data = defaults.data(forKey: "cards"),
      let decoded = try? JSONDecoder().decode([Card].self, from: data)
    else {
      cards = []
      return
    }
    var seen = Set<String>()
    cards = decoded.filter { card in
      guard Self.isValid(card) else { return false }
      return seen.insert(card.id).inserted
    }
  }

  private func matching(_ lesson: Lesson, from: Language, to: Language) -> Card? {
    cards.first { card in
      guard card.from == from, card.to == to else { return false }
      if card.lessonID == lesson.id { return true }
      guard let pair = lesson.personal, let stored = card.personal else { return false }
      return pair.original == stored.original && pair.translated == stored.translated
        && pair.span == stored.span
    }
  }

  func coachingDepth(for input: LearningRequest, card: Card? = nil) -> CoachingDepth {
    let profile = StudyProfile(cards: cards, from: input.source, to: input.target)
    let match = card.flatMap { $0.from == input.source && $0.to == input.target ? $0 : nil }
    return profile.depth(for: match)
  }

  func existing(_ lesson: Lesson) -> Card? {
    matching(lesson, from: source, to: target)
  }

  /// A reminder carries only the scheduling identity. The current sentence
  /// supplies the quiz, so a different saved sentence never appears in the host.
  struct Reminder: Equatable {
    fileprivate let cardID: String
    fileprivate let lessonID: String
    fileprivate let due: Date
    let related: Bool
    let needsWork: Bool
  }

  func reminder(for item: Lesson, includingRelated: Bool, at now: Date = .now) -> Reminder? {
    if let exact = existing(item) {
      guard exact.shouldPrompt(at: now) else { return nil }
      return Reminder(
        cardID: exact.id, lessonID: item.id, due: exact.due, related: false,
        needsWork: exact.needsWork)
    }
    guard includingRelated, source == .zh, target == .en, item.personalTarget == target,
      let pair = item.personal, pair.isVerifiedPattern
    else { return nil }
    let matches = cards.filter { card in
      guard card.from == source, card.to == target, card.shouldPrompt(at: now),
        let stored = card.personal, stored.original != pair.original,
        stored.focus.lowercased() == pair.focus.lowercased(), stored.meaning == pair.meaning
      else { return false }
      return stored.isVerifiedPattern
    }
    guard let first = Card.prioritized(matches, at: now).first else { return nil }
    return Reminder(
      cardID: first.id, lessonID: item.id, due: first.due, related: true, needsWork: first.needsWork
    )
  }

  @discardableResult
  func record(
    _ outcome: AnswerOutcome, for prompt: Reminder, practicing item: Lesson, now: Date = .now
  ) -> Date? {
    guard prompt.lessonID == item.id,
      reminder(for: item, includingRelated: prompt.related, at: now) == prompt,
      let index = cards.firstIndex(where: { $0.id == prompt.cardID })
    else { return nil }
    cards[index].record(outcome, at: now)
    return cards[index].due
  }

  /// Reuse only an exact, explicitly saved pair in its original direction.
  func personalized(_ fresh: [Lesson], for request: LearningRequest) -> [Lesson] {
    guard request.source == source, request.target == target else { return [] }
    let saved = cards.filter {
      $0.from == source && $0.to == target && $0.personal?.original == request.text
    }.sorted { $0.due < $1.due }.compactMap(\.lesson)
    if let entry = saved.first, let pair = entry.personal, pair.kind != .word {
      let siblings = saved.filter { $0.personal?.translated == pair.translated }
      let focuses = Set(siblings.compactMap { $0.personal?.span })
      return siblings
        + fresh.filter {
          guard let other = $0.personal, let span = other.span else { return false }
          return other.translated == pair.translated && !focuses.contains(span)
        }
    }
    if fresh.isEmpty { return saved }
    return fresh.map { existing($0)?.lesson ?? $0 }
  }

  /// Keep all curated senses available when adding personal highlights to a known sentence.
  func includingSavedFocuses(_ curated: [Lesson]) -> [Lesson] {
    guard let first = curated.first else { return [] }
    let sourceText = first.text(source)
    let translations = Set(curated.map { $0.text(target) })
    let additions = cards.filter { card in
      guard card.from == source, card.to == target, let pair = card.personal else { return false }
      return pair.original == sourceText && translations.contains(pair.translated)
    }.compactMap(\.lesson)
    return curated + additions
  }

  /// Bring the selected span into view without dropping the other senses or suggestions.
  func prioritizing(_ focus: Lesson, among items: [Lesson]) -> [Lesson] {
    let selected = existing(focus)?.lesson ?? focus
    let others = items.filter {
      $0.text(source) != selected.text(source) || $0.text(target) != selected.text(target)
        || $0.span(in: target) != selected.span(in: target)
    }
    return [selected] + others
  }

  func saved(_ lesson: Lesson) -> Bool { existing(lesson) != nil }

  func toggle(_ lesson: Lesson) {
    if let card = existing(lesson) {
      remove(card)
    } else {
      cards.insert(Card(lesson, from: source, to: target), at: 0)
    }
  }

  static func isValid(_ card: Card) -> Bool {
    guard let from = Language(rawValue: card.source), from == .zh || from == .en,
      let to = Language(rawValue: card.target), from != to, card.lesson != nil
    else { return false }
    return true
  }

  @discardableResult
  func addCopy(_ card: Card) -> Bool {
    guard Self.isValid(card), let lesson = card.lesson,
      matching(lesson, from: card.from, to: card.to) == nil
    else { return false }
    cards.insert(card, at: 0)
    return true
  }

  func record(_ outcome: AnswerOutcome, for card: Card, now: Date = .now) {
    guard let i = cards.firstIndex(where: { $0.id == card.id }) else { return }
    cards[i].record(outcome, at: now)
  }

  func remove(_ card: Card) { cards.removeAll { $0.id == card.id } }
  func review(_ card: Card, recalled: Bool) {
    record(recalled ? .correct : .missed, for: card)
  }
}
