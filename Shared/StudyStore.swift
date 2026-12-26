import SwiftUI

@Observable final class StudyStore {
  var source = Language(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .zh {
    didSet { UserDefaults.standard.set(source.rawValue, forKey: "source") }
  }
  private var targets =
    UserDefaults.standard.dictionary(forKey: "targets") as? [String: String] ?? [:]
  var target: Language {
    get { Language(rawValue: targets[source.rawValue] ?? "") ?? source.other }
    set {
      guard newValue != source else { return }
      targets[source.rawValue] = newValue.rawValue
      UserDefaults.standard.set(targets, forKey: "targets")
    }
  }
  private(set) var cards: [Card] = {
    guard let data = UserDefaults.standard.data(forKey: "cards"),
      let decoded = try? JSONDecoder().decode([Card].self, from: data)
    else { return [] }
    return decoded.filter { $0.lesson != nil }
  }()
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(cards), forKey: "cards") }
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
