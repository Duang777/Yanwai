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

  func saved(_ lesson: Lesson) -> Bool {
    let id = Card(lesson, from: source, to: target).id
    return cards.contains { $0.id == id }
  }

  func toggle(_ lesson: Lesson) {
    let card = Card(lesson, from: source, to: target)
    if saved(lesson) { remove(card) } else { cards.insert(card, at: 0) }
  }

  func remove(_ card: Card) { cards.removeAll { $0.id == card.id } }
  func review(_ card: Card, recalled: Bool) {
    guard let i = cards.firstIndex(where: { $0.id == card.id }) else { return }
    cards[i].review(recalled: recalled)
  }
}
