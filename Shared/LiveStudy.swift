import Foundation
import Translation

/// Both surfaces use the same pipeline. Only the main app can request a language download.
enum LiveStudy {
  static func resolve(_ request: LearningRequest) async -> [Lesson] {
    guard !request.text.isEmpty, !Task.isCancelled else { return [] }
    let local = await LearningEngine.shared.local(request)
    guard #available(iOS 26, *), !Task.isCancelled,
      local.first?.personal?.kind != .pattern
    else { return local }
    let from = Locale.Language(identifier: request.source.id)
    let to = Locale.Language(identifier: request.target.id)
    guard await LanguageAvailability().status(from: from, to: to) == .installed,
      !Task.isCancelled
    else { return local }
    do {
      let response = try await TranslationSession(installedSource: from, target: to).translate(
        request.text)
      guard !Task.isCancelled else { return [] }
      let full = await LearningEngine.shared.make(
        request, translation: response.targetText, kind: .system)
      return full.isEmpty ? local : full
    } catch { return local }
  }
}
