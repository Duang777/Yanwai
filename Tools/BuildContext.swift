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
var vocabulary = Set<String>()
var daily = [String: [Substring]]()
for line in try lines("Tools/DailyTerms.txt") {
  let fields = line.split(separator: " ")
  daily[String(fields[0]), default: []].append(contentsOf: fields.dropFirst())
}
let classes = try lines("Tools/Conversation.txt")
let existing = Set(
  classes.flatMap { line in
    line.split(separator: " ").dropFirst(2).map { String($0.prefix(while: { $0 != "/" })) }
  })
for line in classes {
  let parts = line.split(separator: " ")
  let additions = daily.removeValue(forKey: String(parts[0])) ?? []
  let new = additions.filter { !existing.contains(String($0.prefix(while: { $0 != "/" }))) }
  let entries = (Array(parts.dropFirst(2)) + new).map { entry -> String in
    let pair = entry.split(separator: "/")
    let word = String(pair[0])
    vocabulary.insert(word)
    let roman = readings[word] ?? word.applyingTransform(.mandarinToLatin, reverse: false) ?? ""
    let pinyin =
      pair.count == 2
      ? String(pair[1])
      : roman.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
        .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        .lowercased().filter { $0.isASCII && $0.isLetter }
    precondition(!pinyin.isEmpty)
    // Capture the syllable boundaries here. Splitting flattened pinyin in the
    // extension would make readings such as xi'an ambiguous.
    let syllables = roman.folding(
      options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")
    ).lowercased().replacingOccurrences(of: "ü", with: "v").split(whereSeparator: \.isWhitespace)
    let initials = syllables.compactMap(\.first)
    guard initials.count == word.count, initials.allSatisfy({ $0.isASCII && $0.isLetter }) else {
      return word + "/" + pinyin
    }
    let key = String(initials)
    let base = word + "/" + pinyin + "/" + (word.count == 1 ? String(pinyin.prefix(1)) : key)
    // Only emit trustworthy boundaries. Manual pronunciation overrides
    // may differ from the system transliteration.
    guard (2...4).contains(word.count), syllables.joined() == pinyin else { return base }
    return base + "/" + syllables.joined(separator: ".")
  }
  print("\(parts[0])\t\(parts[1])\t" + entries.joined(separator: " "))
}

precondition(daily.isEmpty, "Unknown daily word class")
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

// Sparse word-pair weights are distinct from next-word UI suggestions.
var pairs = Set<String>()
for line in try lines("Tools/ContextPairs.txt") {
  let fields = line.split(separator: " ")
  precondition(fields.count == 4 && Int(fields[0]) != nil && (1...8).contains(Int(fields[1]) ?? 0))
  for prior in fields[2].split(separator: ",") {
    for next in fields[3].split(separator: ",") {
      precondition(
        vocabulary.contains(String(prior)) && vocabulary.contains(String(next)),
        "Unknown word in \(line)")
      precondition(pairs.insert("\(prior)/\(next)").inserted, "Duplicate cue in \(line)")
    }
  }
  print("@\t" + fields.joined(separator: "\t"))
}
