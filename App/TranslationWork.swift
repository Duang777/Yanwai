import Translation

// Keep each non-Sendable session in the task that received it. Only the result crosses to UI.
enum TranslationWork {
  static func action(
    text: String? = nil, finish: @escaping @MainActor @Sendable (String, Bool) -> Void
  ) -> (TranslationSession) async -> Void {
    { session in
      let message: String
      let success: Bool
      do {
        if let text {
          message = try await session.translate(text).targetText
        } else {
          try await session.prepareTranslation()
          message = "语言已就绪。"
        }
        success = true
      } catch {
        success = false
        message = "未完成。请检查系统语言包与设备支持，或稍后重试。"
      }
      guard !Task.isCancelled else { return }
      await finish(message, success)
    }
  }
}
