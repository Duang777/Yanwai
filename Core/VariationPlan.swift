import Foundation

/// Derive a short drill from a verified local sentence. Both the source
/// and the translation must stay identical outside the substituted span.
struct VariationPlan: Identifiable {
  let id: String
  let original: Lesson
  let prompts: [LearningRequest]

  init?(_ lesson: Lesson, from: Language, to: Language) {
    guard from == .zh, to == .en, lesson.personalTarget == to,
      let pair = lesson.personal, pair.kind == .pattern
    else { return nil }
    let input = LearningRequest(pair.original, from: from, to: to)
    let candidates: [String]
    let parse: (LearningRequest) -> EnglishPattern?
    if FollowUp.match(input) != nil {
      candidates = FollowUp.substitutions(pair.original)
      parse = FollowUp.match
    } else {
      candidates = EverydaySentence.substitutions(pair.original)
      parse = EverydaySentence.arrangement
    }
    guard !candidates.isEmpty, let match = parse(input), match.sentence == pair.translated,
      match.focus == pair.focus, let span = pair.span,
      FocusText(pair.translated, language: to).firstSpan(for: pair.focus) == span
    else { return nil }

    let parts = pair.parts()
    let requests = candidates.compactMap { text -> LearningRequest? in
      let request = LearningRequest(text, from: from, to: to)
      guard let variant = parse(request), variant.focus != pair.focus,
        variant.sentence == parts.0 + variant.focus + parts.2
      else { return nil }
      return request
    }
    guard !requests.isEmpty else { return nil }
    id = lesson.id
    original = lesson
    prompts = Array(requests.prefix(3))
  }
}
