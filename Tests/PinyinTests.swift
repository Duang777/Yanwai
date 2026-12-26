import XCTest

@testable import YanwaiCore

final class PinyinTests: XCTestCase {
  func testSegmentationAndPrefixOrdering() {
    let engine = Pinyin(tsv: "a\t啊 阿 呵 锕 吖 嗄 腌\nab\t前\nbc\t后\nc\t尾")
    XCTAssertEqual(engine.candidates("abc").first, Candidate(text: "前尾", consumed: 3))
    XCTAssertEqual(engine.candidates("abz").first, Candidate(text: "前", consumed: 2))
    XCTAssertEqual(engine.candidates("a").map(\.text), ["啊", "阿", "呵", "锕", "吖", "嗄", "腌"])
    XCTAssertTrue(Pinyin(tsv: "").candidates("ab").isEmpty)
    XCTAssertTrue(engine.candidates("中文").isEmpty)
    XCTAssertTrue(engine.candidates(String(repeating: "a", count: Pinyin.maxInput + 1)).isEmpty)
  }

  func testAllBundledRowsKeepFirstCandidateAndValidOffsets() throws {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Resources/Pinyin.tsv")
    let tsv = try String(contentsOf: path, encoding: .utf8)
    let engine = Pinyin(tsv: tsv)
    var keys = Set<String>()
    for line in tsv.split(separator: "\n") {
      let columns = line.split(separator: "\t")
      guard columns.count == 2 else { return XCTFail("Invalid row: \(line)") }
      let key = String(columns[0])
      XCTAssertTrue(keys.insert(key).inserted)
      let first = try XCTUnwrap(columns[1].split(separator: " ").first)
      let result = engine.candidates(key)
      XCTAssertEqual(result.first, Candidate(text: String(first), consumed: key.count), key)
      XCTAssertEqual(Set(result).count, result.count, key)
      XCTAssertTrue(result.allSatisfy { (1...key.count).contains($0.consumed) })
    }
    XCTAssertGreaterThan(keys.count, 25000)
  }
}
