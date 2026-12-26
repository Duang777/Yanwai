import Foundation

/// Shared between the app and keyboard. No network or default recording of typed words.
@MainActor enum DictionaryVault {
  static func load() throws -> PersonalDictionary {
    do {
      guard let data = try SharedVault.dictionary.data() else { return PersonalDictionary() }
      return try PersonalDictionary(data: data)
    } catch { throw PersonalDictionary.Failure.unavailable }
  }

  static func edit(_ change: (inout PersonalDictionary) throws -> Void) throws -> PersonalDictionary
  {
    var dictionary = try load()
    try change(&dictionary)
    do {
      let data = dictionary.entries.isEmpty ? nil : try JSONEncoder().encode(dictionary.entries)
      try SharedVault.dictionary.store(data)
    } catch { throw PersonalDictionary.Failure.unavailable }
    return dictionary
  }
}
