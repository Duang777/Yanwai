import Foundation

/// IDs refer to the bundled table or stable Situation rows. Bump the key if IDs are reassigned.
struct PredictionMemory {
  static let key = "predictionPairs.context14"
  struct Pick: Codable {
    let row, column, count: Int
  }
  private(set) var picks = [Pick]()

  init(defaults: UserDefaults? = nil) {
    if let data = defaults?.data(forKey: Self.key),
      let stored = try? JSONDecoder().decode([Pick].self, from: data)
    {
      picks = Array(stored.filter { $0.count > 0 && $0.count <= 20 }.prefix(100))
    }
  }

  func ranked(_ words: [String], row: Int?) -> [String] {
    guard let row,
      let best = picks.filter({ $0.row == row && $0.count >= 2 })
        .max(by: { $0.count < $1.count }), words.indices.contains(best.column)
    else { return words }
    var result = words
    result.insert(result.remove(at: best.column), at: 0)
    return result
  }

  mutating func record(row: Int, column: Int, defaults: UserDefaults) {
    let old = picks.firstIndex { $0.row == row && $0.column == column }
    let count = old.map { picks.remove(at: $0).count } ?? 0
    picks.insert(Pick(row: row, column: column, count: min(20, count + 1)), at: 0)
    if picks.count > 100 { picks.removeLast() }
    save(defaults)
  }

  func save(_ defaults: UserDefaults) {
    if picks.isEmpty {
      defaults.removeObject(forKey: Self.key)
    } else if let data = try? JSONEncoder().encode(picks) {
      defaults.set(data, forKey: Self.key)
    }
  }

  mutating func clear(_ defaults: UserDefaults) {
    picks.removeAll()
    defaults.removeObject(forKey: Self.key)
  }
}
