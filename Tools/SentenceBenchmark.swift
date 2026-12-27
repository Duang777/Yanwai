import Foundation

@main enum SentenceBenchmark {
  @MainActor static func main() throws {
    func read(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8) }
    let file = CommandLine.arguments.dropFirst().first ?? "Tools/SentenceSamples.tsv"
    if file == "--predictions" {
      let context = try loadConversation(read("Keyboard/Context.tsv"))
      var targets = Set<String>()
      for path in CommandLine.arguments.dropFirst(2) {
        for line in try read(path).split(separator: "\n") {
          let fields = line.split(separator: "\t")
          precondition(fields.count == 2)
          targets.insert(String(fields[1]))
        }
      }
      // Count each sentence once, even if multiple prefixes give a correct suggestion.
      var first = 0
      var topThree = 0
      for text in targets where text.count >= 4 {
        var rank = Int.max
        for n in 2...(text.count - 2) {
          let options = context.next(String(text.prefix(n)), personal: [])
          if let position = options.firstIndex(of: String(text.dropFirst(n))) {
            rank = min(rank, position)
          }
        }
        if rank == 0 { first += 1 }
        if rank < 3 { topThree += 1 }
      }
      print("predictions", targets.count, "first", first, "top3", topThree)
      return
    }
    let automatic = file == "--letters"
    let corpus = try (automatic ? Array(CommandLine.arguments.dropFirst(2)) : [file]).flatMap {
      try read($0).split(separator: "\n")
    }
    let full = Pinyin(tsv: try read("Resources/Pinyin.tsv"))
    let short = Pinyin(tsv: try read("Keyboard/PinyinShortcuts.tsv"))

    let number = KeypadIndex(
      data: try Data(contentsOf: URL(fileURLWithPath: "Keyboard/Keypad.tsv")))
    let name = UUID().uuidString
    guard let domain = UserDefaults(suiteName: name) else { return }
    defer { domain.removePersistentDomain(forName: name) }
    #if OLD_ENGINE
      let session = InputSession(
        defaults: domain, keypadIndex: number, shortcutsDictionary: short, dictionary: { full })
    #else
      let context = try loadConversation(read("Keyboard/Context.tsv"))
      let session = InputSession(
        defaults: domain, conversation: context, keypadIndex: number, shortcutsDictionary: short,
        dictionary: { full })
    #endif
    let evaluation = file.hasSuffix("SentenceSamples.tsv") ? Array(corpus.suffix(20)) : corpus
    for keypad in automatic ? [false] : [false, true] {
      var hits = 0
      var topThree = 0
      var evaluationHits = 0
      var times = [Double]()
      for (i, line) in corpus.enumerated() {
        let parts = line.split(separator: "\t")
        let roman = String(parts[0])
        let code = keypad ? KeypadIndex.code(roman) : roman
        session.clear()
        for letter in code {
          let delta = ContinuousClock().measure {
            session.type(String(letter), composing: true)
            #if !BASELINE
              if !automatic && file.contains("Compact") && session.pinyin.count == 4
                && !session.compactMode
              {
                session.toggleCompact()
              }
            #endif
          }
          times.append(
            Double(delta.components.seconds) * 1e6 + Double(delta.components.attoseconds) / 1e12)
        }
        if session.choices.prefix(3).contains(
          Candidate(text: String(parts[1]), consumed: code.count))
        {
          topThree += 1
        }
        if session.choices.first == Candidate(text: String(parts[1]), consumed: code.count) {
          hits += 1
          if i >= corpus.count - evaluation.count { evaluationHits += 1 }
        } else {
          print(parts[1], session.choices.first?.text ?? "-")
        }
      }
      times.sort()
      print(
        keypad ? "9" : "26", hits, corpus.count, "top3", topThree, "evaluation", evaluationHits,
        evaluation.count,
        "keystrokes", times.count, "p95 us",
        times[times.count * 95 / 100], "p99", times[times.count * 99 / 100], "max", times.last ?? 0)
    }
  }
}
