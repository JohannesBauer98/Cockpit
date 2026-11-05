import SwiftUI

@main struct VermoegenApp: App {
  @StateObject private var model = AppModel()
  var body: some Scene {
    WindowGroup("Vermögen") {
      RootView(model: model)
        .frame(minWidth: 1080, minHeight: 700)
        .tint(Color(red: 0.22, green: 0.43, blue: 0.36))
    }
    .defaultSize(width: 1360, height: 900)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("PP-XML importieren …", action: model.chooseImport).keyboardShortcut("o")
        Button("PP-XML exportieren …", action: model.chooseExport).keyboardShortcut(
          "e", modifiers: [.command, .shift])
        Button("Datenbank sichern …", action: model.chooseBackup)
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Letzte Änderung rückgängig", action: model.undo).keyboardShortcut("z").disabled(
          model.history.isEmpty)
      }
      CommandGroup(after: .toolbar) {
        Button("Neu berechnen", action: model.refresh).keyboardShortcut("r")
      }
    }
  }
}
