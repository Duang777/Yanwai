import SwiftUI
import UIKit

final class KeyboardController: UIInputViewController {
  private let typing = InputSession()
  private let study = StudyStore()

  override func viewDidLoad() {
    super.viewDidLoad()
    typing.insert = { [weak self] text in self?.textDocumentProxy.insertText(text) }
    typing.delete = { [weak self] in self?.textDocumentProxy.deleteBackward() }

    let host = UIHostingController(rootView: KeyboardView(typing: typing, store: study))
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
    let restricted =
      proxy.isSecureTextEntry == true
      || [.oneTimeCode, .password, .newPassword, .creditCardNumber].contains(proxy.textContentType)
      || [.emailAddress, .URL, .numberPad, .phonePad, .asciiCapableNumberPad, .decimalPad].contains(
        proxy.keyboardType)
    typing.clear(restricted: restricted)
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
    // Only match a suffix typed by this keyboard. Never import surrounding chat.
    if fieldID != textDocumentProxy.documentIdentifier
      || (!typing.recent.isEmpty
        && !(textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(typing.recent))
    {
      resetField()
    }
  }
}
