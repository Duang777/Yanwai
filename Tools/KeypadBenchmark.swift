import Foundation

// Compile with swiftc -O Core/{Pinyin,PinyinAssist,MixedInput,NineKey}.swift Tools/KeypadBenchmark.swift
@main enum KeypadBenchmark {
  static func main() throws {
    let full = Pinyin(tsv: try String(contentsOfFile: "Resources/Pinyin.tsv", encoding: .utf8))
    let abbreviated = Pinyin(
      tsv: try String(contentsOfFile: "Keyboard/PinyinShortcuts.tsv", encoding: .utf8))
    let index = KeypadIndex(data: try Data(contentsOf: URL(fileURLWithPath: "Keyboard/Keypad.tsv")))
    let engine = NineKey(index: index, dictionary: full, shortcuts: abbreviated)
    let phrases = [
      "nihao", "wzlsl", "mingtiankaihui", "keyibangwokaiyixiachuangma", "woyongiphone",
      "fagepdfgeiwo", "woxiangqudongwuyuan", "zaijian", "coffee", "github", "woaini",
    ]
    for digits in [false, true] {
      let queries = phrases.flatMap { word in
        (1...word.count).map { String((digits ? KeypadIndex.code(word) : word).prefix($0)) }
      }
      let clock = ContinuousClock()
      var times = [Double]()
      var checksum = 0
      for _ in 0..<20 {
        for input in queries {
          let elapsed = clock.measure {
            var options =
              digits
              ? engine.resolve(input, filter: nil, preferred: { _ in nil }).suggestions
              : PinyinSuggestions(
                input: input, dictionary: full, shortcuts: abbreviated, fuzzy: false, preferred: nil
              )
            options.mergeLatin(
              input: input, keypad: digits ? engine : nil, dictionary: full, spaced: true,
              index: index)
            checksum += options.choices.count
          }
          times.append(
            Double(elapsed.components.attoseconds) / 1e12 + Double(elapsed.components.seconds) * 1e6
          )
        }
      }
      times.sort()
      print(
        digits ? "nine" : "qwerty", times.count, checksum,
        String(
          format: "microseconds p50=%.2f p95=%.2f p99=%.2f max=%.2f", times[times.count / 2],
          times[times.count * 95 / 100], times[times.count * 99 / 100], times.last ?? 0))
    }
  }
}
