import Foundation

// Compile with Core/Pinyin.swift in release mode. Timings cover lookup only, not drawing.
@main
enum Benchmark {
  static func main() throws {
    let data = try String(contentsOfFile: "Resources/Pinyin.tsv", encoding: .utf8)
    let queries = [
      "wolaiba", "nihao", "wokuaidaole", "xiexieni", "nihaozhongguo", "shi",
      "woshizhongguoren", String(repeating: "x", count: 48), String(repeating: "nihao", count: 9),
    ]
    .flatMap { word in (1...word.count).map { String(word.prefix($0)) } }
    let clock = ContinuousClock()
    let start = clock.now
    let engine = Pinyin(tsv: data)
    let parsed = start.duration(to: clock.now)
    #if ASSIST
      let shortcuts = Pinyin(
        tsv: try String(contentsOfFile: "Keyboard/PinyinShortcuts.tsv", encoding: .utf8))
    #endif
    var times = [Double]()
    var checksum = 0
    for _ in 0..<50 {
      for query in queries {
        let elapsed = clock.measure {
          #if ASSIST
            let result = PinyinSuggestions(
              input: query, dictionary: engine, shortcuts: shortcuts, fuzzy: true, preferred: nil
            ).choices
          #else
            let result = engine.candidates(query)
          #endif
          checksum += result.count + (result.first?.consumed ?? 0)
        }
        times.append(microseconds(elapsed))
      }
    }
    times.sort()
    func percentile(_ p: Int) -> Double { times[(times.count - 1) * p / 100] }
    print("queries=\(times.count) checksum=\(checksum)")
    print(
      String(
        format: "parse_ms=%.2f lookup_us p50=%.2f p95=%.2f p99=%.2f",
        microseconds(parsed) / 1000, percentile(50), percentile(95), percentile(99)))
  }

  static func microseconds(_ elapsed: Duration) -> Double {
    let parts = elapsed.components
    return Double(parts.seconds) * 1e6 + Double(parts.attoseconds) / 1e12
  }
}
