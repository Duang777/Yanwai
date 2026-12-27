import AppKit
import InputMethodKit

@main
enum YanwaiInputSource {
  @MainActor static func main() {
    let app = NSApplication.shared
    let bundle = Bundle.main
    guard let name = bundle.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
      let identifier = bundle.bundleIdentifier,
      let type = bundle.object(forInfoDictionaryKey: "InputMethodServerControllerClass") as? String,
      NSClassFromString(type) === YanwaiInputController.self,
      let server = IMKServer(name: name, bundleIdentifier: identifier)
    else { fatalError("Invalid InputMethodKit configuration") }
    withExtendedLifetime(server) { app.run() }
  }
}
