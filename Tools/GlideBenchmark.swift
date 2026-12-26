import Foundation

/// Synthetic strokes test spelling, independent of which homophone the user wanted.
@main enum GlideBenchmark {
  static func main() throws {
    let keyboard = GlideLayout(width: 396)
    let index = KeypadIndex(data: try Data(contentsOf: URL(fileURLWithPath: "Keyboard/Keypad.tsv")))
    let model = Conversation(
      tsv: try String(contentsOfFile: "Keyboard/Context.tsv", encoding: .utf8))
    let dictionary = Pinyin(
      tsv: try String(contentsOfFile: "Resources/Pinyin.tsv", encoding: .utf8))
    for (language, words) in [
      (
        GlideLanguage.pinyin,
        "nihao xiexie mingtian zaijian jintian gongsi xuexiao xiawu shangwu kaixin wanfan jichang ditie gongyuan niunai xihuan gongzuo jiaotong jiudian pingguo"
      ),
      (
        .english,
        "hello coffee tomorrow thank thanks morning afternoon meeting weekend friend sorry ticket flight museum airport apple ready office team world"
      ),
    ] {
      let start = ContinuousClock.now
      let matcher = GlideMatcher(
        language: language, dictionary: dictionary, index: index, model: model)
      print(language, "Index", start.duration(to: .now))
      var elapsed = [Double]()
      var hit = 0
      var top3 = 0
      for word in words.split(separator: " ").map(String.init) {
        let path = keyboard.path(word)
        for variant in 0..<5 {
          var pts = [CGPoint]()
          for (i, p) in path.enumerated() {
            let prev = path[max(i - 1, 0)]
            let next = path[min(i + 1, path.count - 1)]
            let dx = sin(Double(i + variant * 3)) * 0.16
            let dy = cos(Double(2 * i + variant * 9)) * 0.14
            let t = variant == 0 || i == 0 || i == path.count - 1 ? 0.0 : 0.1
            pts.append(CGPoint(x: p.x + (prev.x - p.x) * t + dx, y: p.y + (prev.y - p.y) * t + dy))
            pts.append(CGPoint(x: p.x + (next.x - p.x) * t + dx, y: p.y + (next.y - p.y) * t + dy))
          }
          let before = ContinuousClock.now
          let result = matcher.choices(for: pts, width: 396)
          let time = before.duration(to: .now).components
          elapsed.append(Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15)
          if result.first?.spelling == word { hit += 1 }
          if result.prefix(3).contains(where: { $0.spelling == word }) {
            top3 += 1
          } else {
            print("miss", word, variant, result.first?.spelling ?? "-")
          }
        }
      }
      print(
        language, "first", hit, "top3", top3, "traces", elapsed.count, "p95 ms",
        elapsed.sorted()[elapsed.count * 95 / 100])
    }
  }
}
