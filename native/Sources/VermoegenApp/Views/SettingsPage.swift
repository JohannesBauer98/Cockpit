import AppKit
import Foundation
import SwiftUI

struct SettingsPage: View {
  @ObservedObject var model: AppModel
  @State private var currency = ""
  @State private var undo = false

  var body: some View {
    PageTitle("Einstellungen", "Basiswährung, Wechselkurse und Änderungsverlauf.")
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio", "Basiswährung und lokaler Datenbestand")
        ActionLine(
          symbol: "eurosign.circle", title: "Basiswährung",
          detail: "Währung für die Gesamtbewertung deines Vermögens."
        ) {
          TextField("Basiswährung", text: $currency).labelsHidden().frame(width: 62)
          Button("Speichern", action: saveCurrency).disabled(
            currency.uppercased() == model.document.baseCurrency)
        }
        Divider()
        ActionLine(
          symbol: "equal.circle", title: "Einstandsmethode",
          detail: "Grundlage für Einstandswerte und Kursgewinne offener Positionen."
        ) {
          Picker("Einstandsmethode", selection: $model.costMethod) {
            Text("FIFO").tag("fifo")
            Text("Gleitender Durchschnitt").tag("movingAverage")
          }.labelsHidden().frame(maxWidth: 210)
        }
        Divider()
        ActionLine(
          symbol: "externaldrive", title: model.projectName,
          detail: "Änderungen werden in der lokalen SQLite-Datenbank gespeichert."
        ) {
          Button("Im Finder zeigen") {
            NSWorkspace.shared.activateFileViewerSelecting([model.dataDirectory])
          }
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Wechselkurse", "Historische Referenzkurse für Fremdwährungsbewertungen")
        ActionLine(
          symbol: "globe.europe.africa", title: "Europäische Zentralbank", detail: rateDetail
        ) {
          Button(action: model.updateExchangeRates) {
            Label("Wechselkurse aktualisieren", systemImage: "arrow.clockwise")
          }.disabled(model.busy)
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio Performance", "Zugang zum Kursdienst")
        ActionLine(
          symbol: "person.crop.circle", title: model.ppSignedIn ? "Mit PP-ID angemeldet" : "PP-ID",
          detail:
            "Die Anmeldung öffnet deinen Browser. Vermögen speichert die Zugangsdaten im eigenen macOS-Schlüsselbundeintrag."
        ) {
          if model.ppSigningIn {
            ProgressView().controlSize(.small).accessibilityLabel("Browser-Anmeldung läuft")
            Button("Anmeldung abbrechen", action: model.cancelPPSignIn)
          } else if model.ppSignedIn {
            Button("Abmelden", action: model.signOutOfPP)
          } else {
            Button("Mit PP-ID anmelden …", action: model.signInToPP)
          }
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(title: "Änderungsverlauf", subtitle: "Letzte Änderungen am geöffneten Portfolio")
        {
          Button {
            undo = true
          } label: {
            Label("Rückgängig …", systemImage: "arrow.uturn.backward")
          }.disabled(model.history.isEmpty)
        }.padding([.horizontal, .top], 14)
        if model.history.isEmpty {
          EmptyPanel(
            "Noch keine Änderungen", "Gespeicherte Änderungen erscheinen hier.",
            symbol: "clock.arrow.circlepath")
        } else {
          Table(model.history) {
            TableColumn("Änderung", value: \.description).width(min: 140)
            TableColumn("Zeitpunkt") { row in
              let date = ISO8601DateFormatter().date(from: row.createdAt)
              Text(
                date?.formatted(
                  .dateTime.day().month().year().hour().minute().locale(WorkbenchFormat.locale))
                  ?? row.createdAt
              )
              .monospacedDigit()
            }.width(min: 114, ideal: 170)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(model.history.count, maxHeight: 275))
        }
      }
    }
    Color.clear.frame(height: 0)
      .onAppear { currency = model.document.baseCurrency }
      .onChange(of: model.document.baseCurrency) { _, value in currency = value }
      .confirmationDialog(
        "Letzte Änderung rückgängig machen?", isPresented: $undo, titleVisibility: .visible
      ) {
        Button("Rückgängig machen", role: .destructive, action: model.undo)
        Button("Abbrechen", role: .cancel) {}
      } message: {
        Text(
          model.history.first?.description
            ?? "Das Portfolio wird auf den vorherigen Stand zurückgesetzt.")
      }
  }

  private var rateDetail: String {
    let rates = model.document.exchangeRates ?? []
    guard !rates.isEmpty else {
      return "Für das Portfolio sind noch keine Referenzkurse gespeichert."
    }
    let currencies = Set(rates.map(\.currency)).sorted().joined(separator: ", ")
    let dates = rates.map(\.date)
    return
      "\(currencies) · \(WorkbenchFormat.dayLabel(dates.min())) bis \(WorkbenchFormat.dayLabel(dates.max()))"
  }

  private func saveCurrency() {
    model.updateDocument("Basiswährung gespeichert") { document in
      document.baseCurrency = try WorkbenchFormat.validatedCurrency(currency)
    }
  }
}
