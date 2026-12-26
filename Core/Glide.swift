import Foundation

enum GlideLanguage: Sendable { case pinyin, english }

struct GlideChoice: Equatable, Sendable {
  let text: String
  let spelling: String
}

/// An immutable result binds candidate membership to the input that produced it.
struct GlidePreview: Sendable {
  let revision: Int
  let choices: [GlideChoice]
}

/// Coordinates in key widths and row heights. Match the insets of the letter rows.
struct GlideLayout {
  static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
  let centers: [UInt8: CGPoint]

  init(width: CGFloat) {
    var result = [UInt8: CGPoint]()
    for (row, letters) in Self.rows.enumerated() {
      let margin: CGFloat = [0, 18, 48][row] * 10 / max(width, 200)
      let step = (10 - 2 * margin) / CGFloat(letters.count)
      for (column, key) in letters.utf8.enumerated() {
        result[key] = CGPoint(x: margin + (CGFloat(column) + 0.5) * step, y: CGFloat(row) + 0.5)
      }
    }
    centers = result
  }

  func path(_ word: String) -> [CGPoint] {
    word.lowercased().utf8.compactMap { centers[$0] }
  }
}

private struct Trace {
  let samples: [CGPoint]
  let length: CGFloat

  /// Sample the path by distance so slow turns and fast straight strokes compare equally.
  init?(_ points: [CGPoint]) {
    guard (2...256).contains(points.count),
      points.allSatisfy({ (-1...11).contains($0.x) && (-1...4).contains($0.y) })
    else { return nil }
    var clean = [points[0]]
    var distances: [CGFloat] = [0]
    var total: CGFloat = 0
    for point in points.dropFirst() {
      let last = clean[clean.count - 1]
      let distance = hypot(point.x - last.x, point.y - last.y)
      if distance < 0.07 { continue }
      total += distance
      clean.append(point)
      distances.append(total)
    }
    guard total >= 1.4 && total <= 95 else { return nil }
    var resampled = [CGPoint]()
    var segment = 1
    for i in 0..<24 {
      let target = total * CGFloat(i) / 23
      while segment + 1 < clean.count && distances[segment] < target { segment += 1 }
      let a = clean[segment - 1]
      let b = clean[segment]
      let t = (target - distances[segment - 1]) / (distances[segment] - distances[segment - 1])
      resampled.append(CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
    }
    samples = resampled
    length = total
  }

  func score(_ other: Trace) -> CGFloat {
    let ratio = abs(length - other.length) / max(length, other.length)
    guard ratio < 0.49 else { return .infinity }
    // A rounded corner can shift all later samples. Allow small, monotonic
    // shifts in alignment without letting an unrelated stroke skip a whole turn.
    let n = samples.count
    var previous = [CGFloat](repeating: .infinity, count: n + 1)
    var current = previous
    previous[0] = 0
    for i in 1...n {
      let low = max(1, i - 2)
      let high = min(n, i + 2)
      current[low - 1] = .infinity
      if high < n { current[high + 1] = .infinity }
      for j in low...high {
        let dx = samples[i - 1].x - other.samples[j - 1].x
        let dy = samples[i - 1].y - other.samples[j - 1].y
        let skip = min(previous[j], current[j - 1]) + 0.18
        current[j] = min(previous[j - 1], skip) + dx * dx + dy * dy
      }
      swap(&previous, &current)
    }
    return previous[n] / CGFloat(n) + ratio * ratio * 2
  }
}

/// Group words by first and last key. Shape comparison only visits nearby buckets.
struct GlideMatcher: Sendable {
  private var buckets = [Int: [String]]()
  private var frequent = Set<String>()
  private let language: GlideLanguage
  private let dictionary: Pinyin

  init(
    language: GlideLanguage, dictionary: Pinyin = .bundled, index: KeypadIndex = .shared,
    model: Conversation = .shared
  ) {
    self.language = language
    self.dictionary = dictionary
    func add(_ word: String) {
      let bytes = word.utf8
      guard (3...20).contains(bytes.count), let start = bytes.first, let end = bytes.last else {
        return
      }
      buckets[Int(start) * 256 + Int(end), default: []].append(word)
    }
    if language == .pinyin {
      frequent = Set(model.readings.keys)
      for word in dictionary.spellings { add(word) }
    } else {
      frequent = Set(MixedInput.vocabulary.map { $0.lowercased() })
      index.forEachEnglishWord { add($0) }
      for word in frequent { add(word) }
    }
  }

  func choices(for points: [CGPoint], width: CGFloat, personal: [PersonalTerm] = [])
    -> [GlideChoice]
  {
    guard let trace = Trace(points), let start = points.first, let end = points.last else {
      return []
    }
    let layout = GlideLayout(width: width)
    var scores = [String: CGFloat]()
    func cost(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
      let dx = a.x - b.x
      let dy = a.y - b.y
      return dx * dx + dy * dy
    }
    func consider(_ word: String, bonus: CGFloat) {
      let path = layout.path(word)
      guard let a = path.first, let b = path.last, let ideal = Trace(path) else { return }
      let score = trace.score(ideal) + 0.35 * (cost(start, a) + cost(end, b)) - bonus
      if score < 0.82 { scores[word] = score }
    }
    for (a, first) in layout.centers where cost(first, start) < 0.93 {
      for (b, last) in layout.centers where cost(last, end) < 0.93 {
        for word in buckets[Int(a) * 256 + Int(b)] ?? [] {
          if Task.isCancelled { return [] }
          consider(word, bonus: frequent.contains(word) ? 0.11 : 0)
        }
      }
    }
    if language == .pinyin {
      for term in personal { consider(term.spelling, bonus: 0.14) }
    }
    let ordered = scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }
    var result = [GlideChoice]()
    var seen = Set<String>()
    var more = [GlideChoice]()
    for (key, score) in ordered.prefix(6) {
      if let first = ordered.first, score > first.value + 0.46 { break }
      let items =
        language == .english
        ? [key]
        : personal.filter { $0.spelling == key }.map(\.text) + dictionary.direct(key, limit: 5)
      for (rank, text) in items.enumerated() {
        guard rank == 0 || key == ordered.first?.key, seen.insert(text).inserted else { continue }
        let choice = GlideChoice(text: text, spelling: key)
        if rank == 0 {
          result.append(choice)
        } else {
          more.append(choice)
        }
      }
    }
    result.insert(contentsOf: more, at: min(2, result.count))
    return Array(result.prefix(9))
  }
}

actor GlideWorker {
  static let shared = GlideWorker()
  private var pinyin: GlideMatcher?
  private var english: GlideMatcher?

  func choices(
    for points: [CGPoint], width: CGFloat, language: GlideLanguage, personal: [PersonalTerm]
  ) -> [GlideChoice] {
    guard !Task.isCancelled else { return [] }
    switch language {
    case .english:
      if english == nil { english = GlideMatcher(language: language) }
      return english?.choices(for: points, width: width) ?? []
    case .pinyin:
      if pinyin == nil { pinyin = GlideMatcher(language: language) }
      return pinyin?.choices(for: points, width: width, personal: personal) ?? []
    }
  }
}
