import Foundation

// Run from the project root with jieba 0.42.1 dict.txt. Keep the core
// lexicon separate: its byte offsets are used by existing preferences.
func lines(_ path: String) throws -> [Substring] {
  try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
}
let base = Set(
  try lines("Resources/Pinyin.tsv").flatMap {
    $0.split(separator: "\t")[1].split(separator: " ").map(String.init)
  })
let readings = Dictionary(
  uniqueKeysWithValues: try lines("Resources/Readings.tsv").map {
    let parts = $0.split(separator: "\t")
    return (String(parts[0]), String(parts[1]))
  })
let codes = Array("22233344455566677778889999".utf8)
let tags: Set<Substring> = ["n", "v", "i", "l", "ns", "nz", "nt", "vn", "a", "d", "t", "j"]
var entries = [String: (Int, String)]()
for line in try lines(CommandLine.arguments[1]) {
  let parts = line.split(separator: " ")
  guard parts.count >= 3, let count = Int(parts[1]), count >= 3, tags.contains(parts[2]),
    (2...6).contains(parts[0].count),
    parts[0].unicodeScalars.allSatisfy({ (0x4e00...0x9fff).contains($0.value) })
  else { continue }
  entries[String(parts[0])] = (count, "")
}
for line in try lines("Tools/DailyTerms.txt") where !line.hasPrefix("#") {
  for token in line.split(separator: " ").dropFirst() {
    let parts = token.split(separator: "/")
    entries[String(parts[0])] = (1_000_000, parts.count == 2 ? String(parts[1]) : "")
  }
}
var rows = [String: [String]]()
for (text, source) in entries.sorted(by: {
  $0.value.0 == $1.value.0 ? $0.key < $1.key : $0.value.0 > $1.value.0
}) where !base.contains(text) {
  var latin =
    source.1.isEmpty
    ? readings[text] ?? text.applyingTransform(.mandarinToLatin, reverse: false) ?? "" : source.1
  // Respect reviewed polyphones inside longer compounds (地球仪, 音乐节).
  if source.1.isEmpty && readings[text] == nil {
    var syllables = latin.split(separator: " ").map(String.init)
    let chars = Array(text)
    if chars.count == syllables.count {
      var start = 0
      while start + 1 < chars.count {
        var step = 1
        for end in stride(from: min(start + 4, chars.count), through: start + 2, by: -1) {
          if let phrase = readings[String(chars[start..<end])] {
            syllables.replaceSubrange(
              start..<end, with: phrase.split(separator: " ").map(String.init))
            step = end - start
            break
          }
        }
        start += step
      }
      latin = syllables.joined(separator: " ")
    }
  }
  let key = latin.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
    .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    .lowercased().filter { $0.isASCII && $0.isLetter }
  guard (2...24).contains(key.utf8.count) else { continue }
  let digits = String(decoding: key.utf8.map { codes[Int($0 - 97)] }, as: UTF8.self)
  rows[digits, default: []].append(key + "/" + text)
}
for key in rows.keys.sorted() { print(key + "\t" + rows[key]!.joined(separator: " ")) }
