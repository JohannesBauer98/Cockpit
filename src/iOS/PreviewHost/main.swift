#if os(macOS) && DEBUG
import AppKit
import CockpitPhoneUI
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--list-scenes" {
  print(PhonePreviewRenderer.sceneIDs.joined(separator: "\n"))
  exit(0)
}
if arguments.count == 2, arguments[0] == "--verify-workflow" {
  do {
    try await PhonePreviewRenderer.verifyWorkflow(fixture: URL(fileURLWithPath: arguments[1]))
    print("Phone document, backup, booking, history and import checks passed.")
    exit(0)
  } catch {
    print("Phone workflow failed: \(error.localizedDescription)")
    exit(1)
  }
}
guard arguments.count >= 3, ["en", "de"].contains(arguments[2]) else {
  print("Usage: CockpitPhonePreview <synthetic.xml> <output-dir> <en|de> [scenes...]")
  exit(2)
}
UserDefaults.standard.setVolatileDomain(
  ["interfaceLanguage": arguments[2], "hidesFinancialValues": false], forName: UserDefaults.argumentDomain)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
  do {
    try await PhonePreviewRenderer.run(fixture: URL(fileURLWithPath: arguments[0]),
      output: URL(fileURLWithPath: arguments[1], isDirectory: true),
      scenes: arguments.count > 3 ? Array(arguments.dropFirst(3)) : PhonePreviewRenderer.sceneIDs)
    exit(0)
  } catch {
    print("Phone preview: \(error.localizedDescription)")
    exit(1)
  }
}
app.run()
#endif
