import Foundation
import Testing

@testable import YanwaiCore

struct AITranslationTests {
  let input = LearningRequest("雨停了，我们去河边散步吧。", from: .zh, to: .en)
  let endpoint = "https://example.org/v1/chat/completions"

  @Test func configurationRejectsUnexpectedDestinations() throws {
    for bad in [
      "http://example.org/chat/completions", "https://user@example.org/chat/completions",
      endpoint + "?key=test", endpoint + "#secret", "https://example.org",
    ] {
      #expect(throws: AIError.address) {
        _ = try ModelService(address: bad, model: "test", key: "")
      }
    }
    #expect(throws: AIError.configuration) {
      _ = try ModelService(address: endpoint, model: "  ", key: "")
    }
    #expect(throws: AIError.configuration) {
      _ = try ModelService(address: endpoint, model: "example", key: "x\ny")
    }
  }

  @Test func onlyTheCurrentSentenceIsInTheUserMessage() throws {
    let config = try ModelService(address: endpoint, model: "sample", key: "dummy-test-value")
    let request = try ChatTranslator.request(input, service: config)
    let body = try #require(request.httpBody)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == endpoint)
    #expect(!String(decoding: body, as: UTF8.self).contains("dummy-test-value"))
    let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let messages = try #require(object["messages"] as? [[String: String]])
    #expect(messages.count == 2)
    #expect(messages.last?["content"] == input.text)
    #expect(messages.first?["content"]?.contains("English") == true)
  }

  @Test func dedicatedTranslatorReceivesSingleInstruction() throws {
    let config = try ModelService(address: endpoint, model: "hy-mt-local", key: "")
    let request = try ChatTranslator.request(input, service: config)
    let body = try #require(request.httpBody)
    let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let messages = try #require(object["messages"] as? [[String: String]])
    #expect(messages.count == 1)
    #expect(messages.first?["content"]?.hasSuffix(input.text) == true)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
  }

  @Test func outputBecomesLearnableAndKeepsTheOriginal() async throws {
    let data = Data(#"{"choices":[{"message":{"content":"The rain has stopped."}}]}"#.utf8)
    let output = try ChatTranslator.decode(data, status: 200, input: input)
    let items = await LearningEngine(url: nil).make(input, translation: output, kind: .ai)
    let item = try #require(items.first)
    #expect(item.text(.zh) == input.text)
    #expect(item.personal?.kind == .ai)
    #expect(item.text(.en, hidden: true).contains("____"))
    #expect(
      try JSONDecoder().decode(
        Card.self, from: JSONEncoder().encode(Card(item, from: .zh, to: .en))
      ).lesson?.text(.en) == output)
  }

  @Test func failuresDoNotBecomeLearningCards() throws {
    for code in [401, 403, 429, 500] {
      #expect(throws: AIError.self) {
        _ = try ChatTranslator.decode(Data(), status: code, input: input)
      }
    }
    for text in [
      "", "    ", input.text, "无法翻译", "<think>internal", String(repeating: "a", count: 1201),
    ] {
      #expect(throws: AIError.invalid) { _ = try TranslationPrompt.validated(text, for: input) }
    }
  }

  @Test func savedDesignsAreIndependentAndRecoverable() throws {
    var shelf = DesignShelf()
    let first = KeyboardDesign(radius: 12, size: 18, face: .serif)
    let second = KeyboardDesign(radius: 3, size: 24, face: .mono)
    shelf.save(first, in: 1)
    shelf.save(second, in: 2)
    shelf.save(first, in: 7)
    let restored = DesignShelf(data: try JSONEncoder().encode(shelf))
    #expect(restored.slots.count == 2)
    #expect(restored.slots[1] == first)
    #expect(restored.selection == second)
    shelf.remove(2)
    #expect(shelf.selection == nil)
    #expect(shelf.slots[1] == first)
    #expect(DesignShelf(data: Data()).selection == nil)
    shelf.save(KeyboardDesign(radius: 99), in: 3)
    #expect(DesignShelf(data: try JSONEncoder().encode(shelf)).slots[3] == nil)
  }

  @Test func textContrastAndMixing() {
    #expect(!KeyboardDesign.darkText(on: 0x110A22))
    #expect(KeyboardDesign.darkText(on: 0xFFF0AB))
    #expect(KeyboardDesign.blend(0x200010, with: 0x405030, percent: 50) == 0x302820)
  }
}
