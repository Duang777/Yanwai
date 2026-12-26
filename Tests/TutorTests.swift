import Foundation
import Testing

@testable import YanwaiCore

struct TutorTests {
  private let request = TutorRequest(input: LearningRequest("我想去公园", from: .zh, to: .en))
  private let json =
    #"{"casual":"I want to go to the park.","polite":"I'd like to go to the park.","tip":"I'd like to 更委婉。","focus":"want to go","example":"I want to go home.","cue":"我想回家。"}"#

  @Test func sceneSelectionChangesOnlyInstructions() {
    for scene in TutorScene.allCases where scene != .general {
      var tailored = request
      tailored.scene = scene
      #expect(tailored.content == request.content)
      #expect(tailored.instructions.contains(scene.rawValue))
      #expect(TutorReply.offline(tailored) == nil)
    }
  }

  @Test func schemaIsOptInAndNeverChangesTranslation() throws {
    let old = #"{"endpoint":"https://example.org/v1/chat/completions","key":"","model":"general"}"#
    let plain = try JSONDecoder().decode(ModelService.self, from: Data(old.utf8))
    let structured = try ModelService(
      address: plain.endpoint.absoluteString, model: plain.model, key: "", structuredTutor: true)
    let standard = try ChatTranslator.teacherRequest(request, service: plain)
    let translated = try ChatTranslator.request(request.input, service: structured)
    for post in [standard, translated] {
      let data = try #require(post.httpBody)
      #expect(!String(decoding: data, as: UTF8.self).contains("response_format"))
    }
    let post = try ChatTranslator.teacherRequest(request, service: structured)
    let data = try #require(post.httpBody)
    let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let format = try #require(body["response_format"] as? [String: Any])
    #expect(format["type"] as? String == "json_schema")
    let definition = try #require(format["json_schema"] as? [String: Any])
    let schema = try #require(definition["schema"] as? [String: Any])
    #expect(
      schema["required"] as? [String] == ["casual", "polite", "tip", "focus", "example", "cue"])
  }

  @Test func oneIntentTwoVoicesAndTransfer() async throws {
    let reply = try TutorReply.decode("```json\n" + json + "\n```", for: request)
    let lesson = try await LearningEngine(url: nil).teach(request, reply: reply, local: false)
    #expect(lesson.casual.personal?.kind == .ai)
    #expect(lesson.casual.text(.en, hidden: true) == "I ____ to the park.")
    #expect(lesson.polite.text(.zh) == request.input.text)
    #expect(lesson.polite.text(.en) == "I'd like to go to the park.")
    #expect(lesson.practice?.text(.zh) == "我想回家。")
    #expect(lesson.practice?.text(.en, hidden: true) == "I ____ home.")
  }

  @Test func malformedContentDoesNotBecomeALesson() throws {
    for bad in [
      "", "```\n```", "not json", json + json,
      json.replacingOccurrences(
        of: "want to go", with: "run", options: [], range: json.range(of: "want to go")),
      json.replacingOccurrences(of: "I'd like to go", with: "I want to go"),
      json.replacingOccurrences(of: "更委婉", with: "polite"),
      json.replacingOccurrences(of: "the park.", with: "the park.\\n"),
      json.replacingOccurrences(of: "I'd like to go to the park.", with: "请再试一次。"),
    ] {
      #expect(throws: AIError.invalid) { _ = try TutorReply.decode(bad, for: request) }
    }
    var focused = request
    focused.practiceFocus = "park"
    #expect(throws: AIError.invalid) { _ = try TutorReply.decode(json, for: focused) }
  }

  @Test func badTransferKeepsTheValidatedOriginal() throws {
    for bad in [
      json.replacingOccurrences(of: "I want to go home.", with: "I am going home."),
      json.replacingOccurrences(of: "我想回家。", with: "I want to go home."),
      json.replacingOccurrences(of: "我想回家。", with: "我想去公园。"),
    ] {
      let reply = try TutorReply.decode(bad, for: request)
      #expect(reply.practice(for: request) == nil)
    }
  }

  @Test func requestOnlyIncludesPreviewedMaterial() throws {
    var focused = request
    focused.practiceFocus = "want to go"
    let endpoint = "https://example.org/v1/chat/completions"
    let service = try ModelService(address: endpoint, model: "general", key: "fake-test-token")
    let post = try ChatTranslator.teacherRequest(focused, service: service)
    let body = try #require(post.httpBody)
    #expect(!String(decoding: body, as: UTF8.self).contains(service.key))
    let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let messages = try #require(object["messages"] as? [[String: String]])
    #expect(messages.count == 2)
    #expect(messages.last?["content"] == "原句：我想去公园\n练习重点：want to go")
    let translationOnly = try ModelService(address: endpoint, model: "HY-MT-local", key: "")
    #expect(throws: AIError.teacher) {
      _ = try ChatTranslator.teacherRequest(request, service: translationOnly)
    }
  }

  @Test func offlineContrastsAreExplicitAndBounded() async throws {
    let engine = LearningEngine(url: nil)
    for sentence in ["我来吧", "等等我", "今天有空吗？", "我想去公园", "我明天想去博物馆"] {
      let value = TutorRequest(input: .init(sentence, from: .zh, to: .en))
      let reply = try #require(TutorReply.offline(value))
      let lesson = try await engine.teach(value, reply: reply, local: true)
      #expect(lesson.local && lesson.casual.personal?.kind == .pattern)
      #expect(lesson.practice?.segments(.en).1 == reply.focus)
    }
    #expect(TutorReply.offline(.init(input: .init("我不想去公园", from: .zh, to: .en))) == nil)
    #expect(TutorReply.offline(.init(input: .init("等等我", from: .zh, to: .ja))) == nil)
  }

  @Test func localEnglishCompletionsStayOnPrefix() async {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/Words.sqlite")
    let engine = LearningEngine(url: url)
    #expect(await engine.completions(for: "Tomor").first == "Tomorrow")
    #expect(await engine.completions(for: "PLEA").first == "PLEASE")
    #expect(await engine.completions(for: "a@b").isEmpty)
    let words = await engine.completions(for: "sun")
    #expect(!words.isEmpty && words.allSatisfy { $0.hasPrefix("sun") && $0 != "sun" })
    #expect(words.count <= 4 && Set(words).count == words.count)
  }

  @Test func chatPinyin() throws {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/Pinyin.tsv")
    let pinyin = Pinyin(tsv: try String(contentsOf: path, encoding: .utf8))
    #expect(pinyin.candidates("bang").first?.text == "帮")
    #expect(pinyin.candidates("bangwokaichuang").first?.text == "帮我开窗")
    #expect(pinyin.candidates("keyibangwokaiyixiachuangma").first?.text == "可以帮我开一下窗吗")
  }
}
