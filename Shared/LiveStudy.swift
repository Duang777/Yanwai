import Foundation
import FoundationModels
import Security

/// Never put a provider token in the app bundle, defaults, or a URL.
enum SharedVault: String {
  case dictionary = "personal-terms-v1"
  case model = "translator-v1"
  case appearance = "keyboard-design-v1"
  static func lookup(service: String) -> [String: Any] {
    var attributes: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
    if let group = Bundle.main.object(forInfoDictionaryKey: "AIKeychainGroup") as? String,
      !group.isEmpty
    {
      attributes[kSecAttrAccessGroup as String] = group
    }
    return attributes
  }

  private var query: [String: Any] {
    var attributes = Self.lookup(service: "yanwai.ai")
    attributes[kSecAttrAccount as String] = rawValue
    return attributes
  }

  func data() throws -> Data? {
    var args = query
    args[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(args as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = item as? Data else { throw AIError.storage }
    return data
  }

  func store(_ info: Data?) throws {
    guard let info else {
      let status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw AIError.storage }
      return
    }
    let updates: [String: Any] = [
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      kSecValueData as String: info,
    ]
    let status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
    if status == errSecItemNotFound {
      let entry = query.merging(updates) { _, value in value }
      guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw AIError.storage }
    } else if status != errSecSuccess {
      throw AIError.storage
    }
  }
}

enum ModelVault {
  static func read() throws -> ModelService? {
    guard let data = try SharedVault.model.data() else { return nil }
    let info = try JSONDecoder().decode(ModelService.self, from: data)
    return try ModelService(
      address: info.endpoint.absoluteString, model: info.model, key: info.key,
      structuredTutor: info.structuredTutor == true)
  }
  static func save(_ info: ModelService?) throws {
    try SharedVault.model.store(info.map { try JSONEncoder().encode($0) })
  }
}

/// Typing only queries the offline dictionary. Model inference always requires a separate action.
enum LiveStudy {
  static func resolve(_ request: LearningRequest) async -> [Lesson] {
    await LearningEngine.shared.local(request)
  }

  static func supportsDevice(_ input: LearningRequest) -> Bool {
    guard #available(iOS 26, *) else { return false }
    let model = SystemLanguageModel.default
    return model.isAvailable
      && [input.source, input.target].allSatisfy {
        model.supportsLocale(Locale(identifier: $0.speechLocale))
      }
  }

  static func translate(_ input: LearningRequest, using service: ModelService?) async throws
    -> [Lesson]
  {
    let result: String
    if let service {
      result = try await ChatTranslator.translate(input, service: service)
    } else {
      guard #available(iOS 26, *), supportsDevice(input) else { throw AIError.unavailable }
      let session = LanguageModelSession(instructions: TranslationPrompt.instructions(input))
      let response = try await session.respond(to: input.text)
      result = try TranslationPrompt.validated(response.content, for: input)
    }
    try Task.checkCancellation()
    let items = await LearningEngine.shared.make(input, translation: result, kind: .ai)
    guard !items.isEmpty else { throw AIError.invalid }
    return items
  }
}

@MainActor @Observable
final class TranslationJob {
  private(set) var busy = false
  private(set) var error: String?
  private(set) var service: ModelService?
  private(set) var preview: LearningRequest?
  private var task: Task<Void, Never>?
  private var serial = 0

  func cancel() {
    task?.cancel()
    task = nil
    busy = false
    preview = nil
    service = nil
    error = nil
    serial += 1
  }

  func prepare(_ request: LearningRequest, networkAllowed: Bool) {
    cancel()
    guard !request.text.isEmpty else {
      error = AIError.empty.localizedDescription
      return
    }
    do {
      let configured = try ModelVault.read()
      if configured != nil && !networkAllowed { throw AIError.access }
      if configured == nil && !LiveStudy.supportsDevice(request) { throw AIError.unavailable }
      service = configured
      preview = request
    } catch {
      self.error = networkAllowed ? error.localizedDescription : AIError.access.localizedDescription
    }
  }

  func confirm(
    _ current: LearningRequest, networkAllowed: Bool,
    apply: @escaping @MainActor ([Lesson]) -> Void
  ) {
    guard let input = preview, input == current, !busy else {
      cancel()
      return
    }
    if service != nil && !networkAllowed {
      cancel()
      error = AIError.access.localizedDescription
      return
    }
    let ticket = serial
    busy = true
    error = nil
    task = Task { [weak self, service] in
      do {
        let items = try await LiveStudy.translate(input, using: service)
        guard let self, ticket == self.serial, !Task.isCancelled else { return }
        self.cancel()
        apply(items)
      } catch {
        guard let self, ticket == self.serial, !Task.isCancelled else { return }
        self.busy = false
        self.error =
          (error as? AIError)?.localizedDescription ?? AIError.invalid.localizedDescription
      }
    }
  }
}
