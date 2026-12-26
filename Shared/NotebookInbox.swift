import Foundation
import Security

/// One device-only item per explicitly requested copy. Don't overwrite a second pending card
/// when the app and keyboard are both active.
@MainActor
enum NotebookInbox {
  private static var base: [String: Any] {
    SharedVault.lookup(service: "yanwai.notebook.inbox.v1")
  }

  static func enqueue(_ card: Card) -> Bool {
    guard StudyStore.isValid(card), let data = try? JSONEncoder().encode(card) else { return false }
    var item = base
    item[kSecAttrAccount as String] = UUID().uuidString
    item[kSecValueData as String] = data
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }

  static func receive(into store: StudyStore) {
    var request = base
    request[kSecReturnAttributes as String] = true
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitAll
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let rows = result as? [[String: Any]]
    else { return }
    for row in rows {
      guard let id = row[kSecAttrAccount as String] as? String,
        let data = row[kSecValueData as String] as? Data,
        let card = try? JSONDecoder().decode(Card.self, from: data), StudyStore.isValid(card)
      else { continue }
      store.addCopy(card)
      var completed = base
      completed[kSecAttrAccount as String] = id
      SecItemDelete(completed as CFDictionary)
    }
  }
}
