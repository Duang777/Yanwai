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
      guard card.lesson != nil, let from = Language(rawValue: card.source),
        from == .en || from == .zh, let to = Language(rawValue: card.target), from != to
      else { return false }
      return seen.insert(card.id).inserted
    }
  }

  func existing(_ lesson: Lesson) -> Card? {
    cards.first { card in
      guard card.from == source, card.to == target else { return false }
      if let pair = lesson.personal, let stored = card.personal {
        return pair.original == stored.original && pair.translated == stored.translated
          && pair.focus == stored.focus
      }
      return card.lessonID == lesson.id
    }
  }

  /// Reuse only an exact, explicitly saved pair in its original direction.
  func personalized(_ fresh: [Lesson], for request: LearningRequest) -> [Lesson] {
    guard request.source == source, request.target == target else { return [] }
    let saved = cards.filter {
      $0.from == source && $0.to == target && $0.personal?.original == request.text
    }.sorted { $0.due < $1.due }.compactMap(\.lesson)
    if let entry = saved.first, let pair = entry.personal, pair.kind != .word {
      let siblings = saved.filter { $0.personal?.translated == pair.translated }
      let focuses = Set(siblings.compactMap { $0.personal?.focus })
      return siblings
        + fresh.filter {
          guard let other = $0.personal else { return false }
          return other.translated == pair.translated && !focuses.contains(other.focus)
        }
    }
    if fresh.isEmpty { return saved }
    return fresh.map { existing($0)?.lesson ?? $0 }
  }

  func saved(_ lesson: Lesson) -> Bool { existing(lesson) != nil }

  func toggle(_ lesson: Lesson) {
    if let card = existing(lesson) {
      remove(card)
    } else {
      cards.insert(Card(lesson, from: source, to: target), at: 0)
    }
  }

  func remove(_ card: Card) { cards.removeAll { $0.id == card.id } }
  func review(_ card: Card, recalled: Bool) {
    guard let i = cards.firstIndex(where: { $0.id == card.id }) else { return }
    cards[i].review(recalled: recalled)
  }
}
