import Foundation

@main enum SentenceBenchmark {
  @MainActor static func main() throws {
    func read(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8) }
    let corpus = try read("Tools/SentenceSamples.tsv").split(separator: "\n")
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
      let context = Conversation(tsv: try read("Keyboard/Context.tsv"))
      let session = InputSession(
        defaults: domain, conversation: context, keypadIndex: number, shortcutsDictionary: short,
        dictionary: { full })
    #endif
    let evaluation = corpus.suffix(20)
    for keypad in [false, true] {
      var hits = 0
      var evaluationHits = 0
      var times = [Double]()
      for (i, line) in corpus.enumerated() {
        let parts = line.split(separator: "\t")
        let roman = String(parts[0])
        let code = keypad ? KeypadIndex.code(roman) : roman
        session.clear()
        for letter in code {
          let delta = ContinuousClock().measure { session.type(String(letter), composing: true) }
          times.append(
            Double(delta.components.seconds) * 1e6 + Double(delta.components.attoseconds) / 1e12)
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
        keypad ? "9" : "26", hits, corpus.count, "evaluation", evaluationHits, evaluation.count,
        "keystrokes", times.count, "p95 us",
        times[times.count * 95 / 100], "p99", times[times.count * 99 / 100], "max", times.last ?? 0)
    }
  }
}
