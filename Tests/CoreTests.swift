import XCTest

@testable import YanwaiCore

final class CoreTests: XCTestCase {
  func testDirectionAndAmbiguity() {
    XCTAssertEqual(Lesson.find("我来吧！", from: .zh).map(\.id), ["bill", "task", "first"])
    XCTAssertEqual(Lesson.find(" IT'S on me.", from: .en).map(\.id), ["bill", "fault"])
    XCTAssertTrue(Lesson.find("   !", from: .zh).isEmpty)
    XCTAssertTrue(Lesson.find("other", from: .en).isEmpty)
  }

  func testCatalog() {
    XCTAssertEqual(Set(Lesson.all.map(\.id)).count, Lesson.all.count)
    for lesson in Lesson.all {
      for language in Language.allCases {
        XCTAssertFalse(lesson.segments(language).1.isEmpty)
        XCTAssertFalse(lesson.text(language).contains("["))
        XCTAssertTrue(lesson.text(language, hidden: true).contains("____"))
      }
    }
  }

  func testScheduleAndPersistence() throws {
    let date = Date(timeIntervalSince1970: 20)
    var card = Card(Lesson.all[0], from: .zh, to: .ko)
    card.review(recalled: true, now: date)
    XCTAssertEqual(card.due.timeIntervalSince(date), 86400)
    card.review(recalled: false, now: date)
    XCTAssertEqual(card.successes, 0)
    XCTAssertEqual(card.due.timeIntervalSince(date), 600)
    XCTAssertEqual(try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(card)), card)
  }

  func testPinyin() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Resources/Pinyin.tsv")
    let ime = Pinyin(tsv: try String(contentsOf: url, encoding: .utf8))
    for (py, expected) in [
      "nihao": "你好", "wolaiba": "我来吧", "wokuaidaole": "我快到了", "nihaozhongguo": "你好中国",
      "xiexie": "谢谢", "lvyou": "旅游", "nver": "女儿",
    ] {
      XCTAssertEqual(ime.candidates(py).first?.text, expected)
    }
    XCTAssertTrue(ime.candidates("wolaib").contains(Candidate(text: "我来", consumed: 5)))
    XCTAssertTrue(ime.candidates("z").isEmpty)
    XCTAssertTrue(ime.candidates("").isEmpty)
  }
}
