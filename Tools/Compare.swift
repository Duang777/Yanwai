import Foundation

@main enum Compare {
  static func main() throws {
    let data = try String(contentsOfFile: "Resources/Pinyin.tsv", encoding: .utf8)
    let reference = ReferencePinyin(tsv: data)
    let new = Pinyin(tsv: data)
    var count = 0
    var keys = Set<String>()
    for line in data.split(separator: "\n") {
      let word = String(line.split(separator: "\t")[0])
      for i in 1...word.count { keys.insert(String(word.prefix(i))) }
    }
    for py in keys {
      let old = reference.candidates(py)
      let candidates = new.candidates(py)
      guard old.count == candidates.count,
        zip(old, candidates).allSatisfy({ $0.text == $1.text && $0.consumed == $1.consumed })
      else {
        print("Mismatch", py)
        exit(1)
      }
      count += 1
    }
    print(count, "prefixes checked")
  }
}
