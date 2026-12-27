import SwiftUI
import UIKit

@MainActor @Observable
final class KeyboardField {
  var networkAllowed = false
  var returnTitle = "换行"
  var appearance: ColorScheme?

  func update(from proxy: UITextDocumentProxy) {
    appearance =
      switch proxy.keyboardAppearance {
      case .dark: .dark
      case .light: .light
      default: nil
      }
    returnTitle =
      switch proxy.returnKeyType {
      case .search, .google, .yahoo: "搜索"
      case .send: "发送"
      case .done: "完成"
      case .go: "前往"
      case .next: "下一项"
      case .join: "加入"
      case .continue: "继续"
      default: "换行"
      }
  }
}

final class KeyboardController: UIInputViewController {
  private let wardrobe = KeyboardWardrobe()
  private let typing = InputSession()
  private let field = KeyboardField()
  private let study = StudyStore()

  override func viewDidLoad() {
    super.viewDidLoad()
    Task.detached(priority: .userInitiated) {
      _ = Pinyin.bundled
      _ = Pinyin.shortcuts
      _ = KeypadIndex.shared
      _ = Conversation.shared
    }
    typing.insert = { [weak self] text in self?.textDocumentProxy.insertText(text) }
    typing.matchesHost = { [weak self] suffix in
      guard let self, self.fieldID == self.textDocumentProxy.documentIdentifier,
        self.textDocumentProxy.selectedText?.isEmpty != false
      else { return false }
      return self.textDocumentProxy.documentContextBeforeInput?.hasSuffix(suffix) == true
    }
    typing.endContextLength = { [weak self] in
      guard let self else { return nil }
      let proxy = self.textDocumentProxy
      guard self.fieldID == proxy.documentIdentifier, proxy.selectedText?.isEmpty != false,
        proxy.documentContextAfterInput?.isEmpty != false, !self.isRestricted(proxy)
      else { return nil }
      if let before = proxy.documentContextBeforeInput { return before.utf16.count }
      return proxy.hasText ? nil : 0
    }
    typing.move = { [weak self] offset in
      self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }
    typing.delete = { [weak self] in self?.textDocumentProxy.deleteBackward() }

    let host = UIHostingController(
      rootView: KeyboardView(typing: typing, store: study, field: field, wardrobe: wardrobe))
    host.sizingOptions = []
    addChild(host)
    view.addSubview(host.view)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    let height = view.heightAnchor.constraint(equalToConstant: 304)
    height.priority = .init(999)
    NSLayoutConstraint.activate([
      height,
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    host.didMove(toParent: self)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    wardrobe.reload()
    typing.reloadTerms((try? DictionaryVault.load()) ?? PersonalDictionary())
    if needsInputModeSwitchKey {
      typing.advance = { [weak self] in self?.advanceToNextInputMode() }
    } else {
      typing.advance = nil
    }
    resetField()
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    typing.clear()
  }

  private var fieldID: UUID?

  private func resetField() {
    let proxy = textDocumentProxy
    fieldID = proxy.documentIdentifier
    field.update(from: proxy)
    field.networkAllowed = hasFullAccess
    typing.clear(restricted: isRestricted(proxy))
  }

  private func isRestricted(_ proxy: UITextDocumentProxy) -> Bool {
    proxy.isSecureTextEntry == true
      || [.oneTimeCode, .password, .newPassword, .creditCardNumber].contains(proxy.textContentType)
      || [.emailAddress, .URL, .numberPad, .phonePad, .asciiCapableNumberPad, .decimalPad].contains(
        proxy.keyboardType)
  }

  override func selectionDidChange(_ textInput: UITextInput?) {
    super.selectionDidChange(textInput)
    reconcileField()
  }

  override func textDidChange(_ textInput: UITextInput?) {
    super.textDidChange(textInput)
    reconcileField()
  }

  private func reconcileField() {
    let proxy = textDocumentProxy
    // A selection or document change invalidates a replacement even if the
    // new field happens to contain exactly the same text.
    if fieldID != proxy.documentIdentifier || proxy.selectedText?.isEmpty == false
      || typing.restricted != isRestricted(proxy)
    {
      resetField()
      return
    }
    // During replacement the session checks the intermediate suffix itself.
    guard !typing.applyingReview else { return }
    if !typing.recent.isEmpty && !(proxy.documentContextBeforeInput ?? "").hasSuffix(typing.recent)
    {
      resetField()
    } else if let receipt = typing.review,
      typing.endContextLength() != receipt.expectedLength
    {
      typing.expireReview(at: receipt.revision)
    }
  }
}
