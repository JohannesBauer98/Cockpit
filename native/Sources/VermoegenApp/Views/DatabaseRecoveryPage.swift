import SwiftUI

struct DatabaseRecoveryPage: View {
  @ObservedObject var model: AppModel

  var body: some View {
    PageTitle("Vermögen öffnen", "Deine Portfoliodaten liegen in einer lokalen SQLite-Datei.")
    Panel {
      EmptyPanel(
        title: "Keine Datenbank geöffnet",
        message: "Öffne eine vorhandene Vermögen-Datei oder lege ein neues Vermögen an.",
        symbol: "externaldrive.badge.exclamationmark"
      ) {
        HStack {
          Button(action: model.chooseOpenDatabase) {
            Label("Vermögen öffnen …", systemImage: "folder")
          }.buttonStyle(.borderedProminent)
          Button(action: model.chooseNewDatabase) {
            Label("Neues Vermögen …", systemImage: "doc.badge.plus")
          }
        }
        Text(model.activeDatabaseURL.lastPathComponent)
          .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
          .accessibilityLabel("Datei \(model.activeDatabaseURL.lastPathComponent)")
      }
    }
  }
}
