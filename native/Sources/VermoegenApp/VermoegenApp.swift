import SwiftUI

@main struct VermoegenApp: App {
  @StateObject private var model = AppModel()
  @AppStorage("hidesFinancialValues") private var hidesFinancialValues = false
  var body: some Scene {
    WindowGroup("Vermögen") {
      RootView(model: model, hidesFinancialValues: $hidesFinancialValues)
        .frame(minWidth: 1080, minHeight: 700)
        .onOpenURL { url in
          if url.pathExtension.lowercased() == "sqlite" { model.openDatabase(url) }
        }
    }
    .defaultSize(width: 1360, height: 900)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Neues Vermögen …", action: model.chooseNewDatabase).keyboardShortcut("n")
        Button("Vermögen öffnen …", action: model.chooseOpenDatabase).keyboardShortcut("o")
        Divider()
        Button("PP-XML importieren …", action: model.chooseImport).keyboardShortcut(
          "i", modifiers: [.command, .shift]
        ).disabled(!model.databaseReady)
        Button("PP-XML exportieren …", action: model.chooseExport).keyboardShortcut(
          "e", modifiers: [.command, .shift]
        ).disabled(!model.databaseReady)
        Button("Datenbank sichern …", action: model.chooseBackup).disabled(!model.databaseReady)
      }
      CommandGroup(after: .undoRedo) {
        Button("Letzte Änderung rückgängig", action: model.undo).disabled(
          !model.databaseReady || model.history.isEmpty)
        Button("Änderung wiederholen", action: model.redo).disabled(
          !model.databaseReady || !model.redoAvailable)
      }
      CommandGroup(after: .toolbar) {
        Button(hidesFinancialValues ? "Werte einblenden" : "Werte ausblenden") {
          hidesFinancialValues.toggle()
        }
        .keyboardShortcut("h", modifiers: [.command, .shift])
        Divider()
        Button("Neu berechnen", action: model.refresh).keyboardShortcut("r").disabled(
          !model.databaseReady)
      }
    }
  }
}
