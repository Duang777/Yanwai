import Foundation

// Deterministic replay: one central error or two separated errors.
// Do not discard ambiguous inputs or cases the baseline already gets right.
@main enum RepairBenchmark {
  static func mutate(_ key: String, kind: Int, numeric: Bool, position: Int? = nil) -> String {
    var bytes = Array(key.utf8)
    var i = position ?? bytes.count / 2
    if kind == 2 {
      while i + 2 < bytes.count && bytes[i] == bytes[i + 1] { i += 1 }
    }
    switch kind {
    case 0: bytes.remove(at: i)
    case 1: bytes.insert(bytes[i], at: i)
    case 2: bytes.swapAt(i, i + 1)
    default:
      let rows = numeric ? ["23", "456", "789"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
      for row in rows {
        let chars = Array(row.utf8)
        if let position = chars.firstIndex(of: bytes[i]) {
          bytes[i] = chars[position + 1 < chars.count ? position + 1 : position - 1]
          break
        }
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }

  @MainActor static func main() throws {
    func read(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8) }
    let model = try loadConversation(read("Keyboard/Context.tsv"))
    let words = Pinyin(tsv: try read("Resources/Pinyin.tsv"))
    let short = Pinyin(tsv: try read("Keyboard/PinyinShortcuts.tsv"))
    let index = KeypadIndex(data: try Data(contentsOf: URL(fileURLWithPath: "Keyboard/Keypad.tsv")))
    let domain = UUID().uuidString
    guard let defaults = UserDefaults(suiteName: domain) else { return }
    defer { defaults.removePersistentDomain(forName: domain) }
    let session = InputSession(
      defaults: defaults, conversation: model, keypadIndex: index, shortcutsDictionary: short,
      dictionary: { words })
    let double = CommandLine.arguments.contains("--double")
    let filename =
      CommandLine.arguments.contains("--replay")
      ? "ReplaySamples" : double ? "LongFormSamples" : "EverydaySamples"
    let lines = try read("Tools/" + filename + ".tsv").split(separator: "\n")
    #if !BASELINE
      let repair = TypoRepair(model: model)
    #endif
    for numeric in [false, true] {
      var direct = [0, 0, 0, 0]
      var recovered = direct
      var falsePrompts = 0
      var times = [Double]()
      for line in lines {
        let fields = line.split(separator: "\t")
        let roman = String(fields[0])
        let target = String(fields[1])
        let raw = numeric ? KeypadIndex.code(roman) : roman
        #if !BASELINE
          session.clear()
          session.type(raw, composing: true)
          if let query = session.repairQuery(), !repair.suggestions(query).isEmpty {
            falsePrompts += 1
          }
        #endif
        for kind in 0..<4 {
          session.clear()
          let key: String
          if double {
            let later = mutate(
              raw, kind: (kind + 1) % 4, numeric: numeric, position: 3 * raw.count / 4)
            key = mutate(later, kind: kind, numeric: numeric, position: raw.count / 4)
          } else {
            key = mutate(raw, kind: kind, numeric: numeric)
          }
          session.type(key, composing: true)
          if session.choices.prefix(3).contains(Candidate(text: target, consumed: key.count)) {
            direct[kind] += 1
            continue
          }
          #if !BASELINE
            guard let query = session.repairQuery() else { continue }
            let start = ContinuousClock.now
            let options = repair.suggestions(query)
            let duration = start.duration(to: .now).components
            times.append(Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
            if options.prefix(3).contains(where: { $0.text == target }) { recovered[kind] += 1 }
          #endif
        }
      }
      times.sort()
      print(
        numeric ? "9" : "26", lines.count * 4, "direct", direct, "extra", recovered, "total",
        direct.reduce(0, +) + recovered.reduce(0, +), "prompts on clean", falsePrompts, "P95 ms",
        times.isEmpty ? 0 : times[times.count * 95 / 100])
    }
  }
}
