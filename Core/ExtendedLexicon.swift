import Foundation

/// Infrequent terms are kept out of the primary dictionary. Binary-search
/// line boundaries in the mapped file without building a second offset table.
struct ExtendedLexicon: Sendable {
  static let candidateLimit = 64
  static let bundled: Self = {
    guard let url = Bundle.main.url(forResource: "Extended", withExtension: "tsv"),
      let data = try? Data(contentsOf: url, options: .mappedIfSafe)
    else { return Self(data: Data()) }
    return Self(data: data)
  }()
  let data: Data

  func matches(_ mask: String, limit: Int = 24) -> [Conversation.Word] {
    guard (2...24).contains(mask.utf8.count), limit > 0, !data.isEmpty else { return [] }
    let needle = Array((KeypadIndex.code(mask) + "\t").utf8)
    return data.withUnsafeBytes { raw in
      let bytes = raw.bindMemory(to: UInt8.self)
      var low = 0
      var high = bytes.count
      while low < high {
        var mid = (low + high) / 2
        while mid > low && bytes[mid - 1] != 10 { mid -= 1 }
        let prefix = bytes[mid..<min(bytes.count, mid + needle.count)]
        if prefix.elementsEqual(needle) {
          let row = bytes[(mid + needle.count)...].prefix(while: { $0 != 10 })
          var results = [Conversation.Word]()
          for token in row.split(separator: 32) {
            guard let slash = token.firstIndex(of: 47) else { continue }
            let key = String(decoding: token[..<slash], as: UTF8.self)
            guard NineKey.matches(key, mask: mask) else { continue }
            let word = String(decoding: token[(slash + 1)...], as: UTF8.self)
            guard !word.isEmpty, word.allSatisfy(MixedInput.isHan) else { continue }
            results.append(.init(text: word, spelling: key, tag: ""))
            if results.count == limit { break }
          }
          return results
        }
        if prefix.lexicographicallyPrecedes(needle) {
          while mid < high && bytes[mid] != 10 { mid += 1 }
          low = mid + 1
        } else {
          high = mid
        }
      }
      return []
    }
  }
}
