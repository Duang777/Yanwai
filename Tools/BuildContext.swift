import Foundation

// Run from the repository root with jieba's dict.txt as the only argument.
func lines(_ path: String) throws -> [Substring] {
  try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").filter {
    !$0.hasPrefix("#")
  }
}

let readings = Dictionary(
  uniqueKeysWithValues: try lines("Resources/Readings.tsv").map { line in
    let fields = line.split(separator: "\t")
    return (String(fields[0]), String(fields[1]))
  })
for line in try lines("Tools/Conversation.txt") {
  let parts = line.split(separator: " ")
  let entries = parts.dropFirst(2).map { entry -> String in
    let pair = entry.split(separator: "/")
    let word = String(pair[0])
    let roman = readings[word] ?? word.applyingTransform(.mandarinToLatin, reverse: false) ?? ""
    let pinyin =
      pair.count == 2
      ? String(pair[1])
      : roman.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
        .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        .lowercased().filter { $0.isASCII && $0.isLetter }
    precondition(!pinyin.isEmpty)
    return word + "/" + pinyin
  }
  print("\(parts[0])\t\(parts[1])\t" + entries.joined(separator: " "))
}

var next = [String: [String]]()
for line in try lines("Tools/NextWords.txt") {
  let words = line.split(separator: " ").map {
    $0.replacingOccurrences(of: "_", with: " ")
  }
  next[words[0]] = Array(words.dropFirst())
}

// Back off to common multi-character lexical completions, not arbitrary single characters.
var counts = [String: [String: Int]]()
for line in try lines(CommandLine.arguments[1]) {
  let parts = line.split(separator: " ")
  guard parts.count >= 2, let freq = Int(parts[1]), freq >= 200, (3...6).contains(parts[0].count),
    parts[0].unicodeScalars.allSatisfy({ (0x4e00...0x9fff).contains($0.value) })
  else { continue }
  for n in 2..<parts[0].count {
    let key = String(parts[0].prefix(n))
    guard next[key] == nil else { continue }
    counts[key, default: [:]][String(parts[0].dropFirst(n))] = freq
  }
}
for (key, options) in counts where options.count >= 2 {
  next[key] = options.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    .prefix(4).map(\.key)
}
for key in next.keys.sorted() { print((["+", key] + next[key]!).joined(separator: "\t")) }
