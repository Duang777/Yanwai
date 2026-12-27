import Foundation
import Testing

@testable import YanwaiCore

struct VariationTests {
  private let engine = LearningEngine(
    url: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        "Resources/Words.sqlite"))

  @Test func onlyTheTeachingSpanChanges() async throws {
    for input in [
      "我下班后再给你打电话", "等我忙完再回复你。", "他到家后再联系她", "我开完会再给你回电话", "她到家后不会给他回消息。", "你下班再给我回电话",
      "我们明天下午在公司见面", "我们今天在地铁站见面吗？",
    ] {
      let initial = try #require(await engine.local(.init(input, from: .zh, to: .en)).first)
      let plan = try #require(VariationPlan(initial, from: .zh, to: .en))
      #expect(plan.prompts.count == 3)
      #expect(Set(plan.prompts.map(\.text)).count == plan.prompts.count)
      for request in plan.prompts {
        let item = try #require(await engine.local(request).first)
        let before = initial.segments(.en)
        let after = item.segments(.en)
        #expect(item.text(.zh) != input && item.reading(.en) != nil)
        #expect(after.0 == before.0 && after.2 == before.2 && after.1 != before.1)
        var quiz = RecallQuiz(item, from: .zh, to: .en)
        #expect(quiz.options.count == 3)
        quiz.choose(try #require(quiz.options.first { $0.text != after.1 }))
        #expect(!quiz.solved && quiz.mistake != nil)
        quiz.choose(try #require(quiz.options.first { $0.text == after.1 }))
        #expect(quiz.solved && quiz.firstOutcome == .missed)
      }
      #expect(plan.original.text(.zh) == input && initial.text(.en) == plan.original.text(.en))
    }
  }
  @Test func rejectsUnverifiedIncompleteOrEditedTranslations() async throws {
    let request = LearningRequest("我开完会再给你回电话", from: .zh, to: .en)
    for kind: PersonalLesson.Kind in [.edited, .ai, .word, .pattern] {
      let item = try #require(
        await engine.make(request, translation: "I have a meeting.", kind: kind).first)
      #expect(VariationPlan(item, from: .zh, to: .en) == nil)
    }
    let local = try #require(await engine.local(request).first)
    #expect(VariationPlan(local, from: .zh, to: .ja) == nil)
    #expect(VariationPlan(local, from: .en, to: .zh) == nil)
    let partial = try #require(await engine.local(.init("我没给你回电话", from: .zh, to: .en)).first)
    #expect(VariationPlan(partial, from: .zh, to: .en) == nil)
  }
}
