import AppKit
import Foundation
import PortfolioMarketData
import SwiftUI

struct SettingsPage: View {
  @ObservedObject var model: AppModel
  @Binding var showsInactiveAssets: Bool
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var currency: String
  @State private var undo = false
  @State private var quoteKeys: [QuoteAPIProvider: String] = [:]

  init(model: AppModel, showsInactiveAssets: Binding<Bool>) {
    self.model = model
    _showsInactiveAssets = showsInactiveAssets
    _currency = State(initialValue: model.document.baseCurrency)
  }

  var body: some View {
    PageTitle("Einstellungen", "Anzeige, Basiswährung, Wechselkurse und Änderungsverlauf.")
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Allgemein", "Einstellungen für alle Portfolios")
        ActionLine(
          symbol: "eye", title: "Inaktive Einträge anzeigen",
          detail: "Blendet inaktive Wertpapiere, Konten und Depots in den gefilterten Ansichten ein."
        ) {
          Toggle("Inaktive Einträge anzeigen", isOn: $showsInactiveAssets)
            .toggleStyle(.switch)
            .labelsHidden()
        }
      }.padding(14)
    }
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
        if let url = model.activeDatabaseURL {
          Divider()
          ActionLine(symbol: "externaldrive", title: model.projectName, detail: url.path) {
            Button("Im Finder zeigen") {
              NSWorkspace.shared.activateFileViewerSelecting([url])
            }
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
          if model.exchangeRatesUpdating {
            ProgressView().controlSize(.small).accessibilityLabel("EZB-Kurse werden geladen")
          }
          Button(action: model.updateExchangeRates) {
            Label("Wechselkurse aktualisieren", systemImage: "arrow.clockwise")
          }.disabled(model.exchangeRatesUpdating)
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
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Datenanbieter", "API-Schlüssel für Kurse und Dividenden im macOS-Schlüsselbund")
        ForEach(QuoteAPIProvider.allCases) { provider in
          Divider()
          quoteKeyRow(provider)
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
            TableColumn("Änderung") { row in
              FinancialValue(row.description)
            }.width(min: 140)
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
      .onChange(of: model.document.baseCurrency) { _, value in currency = value }
      .trackPortfolioDraft(
        currency.uppercased() != model.document.baseCurrency
          || quoteKeys.values.contains { !WorkbenchFormat.trimmed($0).isEmpty },
        in: model)
      .confirmationDialog(
        "Letzte Änderung rückgängig machen?", isPresented: $undo, titleVisibility: .visible
      ) {
        Button("Rückgängig machen", role: .destructive, action: model.undo)
        Button("Abbrechen", role: .cancel) {}
      } message: {
        Text(
          (hidesFinancialValues ? nil : model.history.first?.description)
            ?? "Das Portfolio wird auf den vorherigen Stand zurückgesetzt.")
      }
  }

  private func quoteKeyRow(_ provider: QuoteAPIProvider) -> some View {
    let configured = model.configuredQuoteProviders.contains(provider.rawValue)
    let status = configured ? "API-Schlüssel hinterlegt" : "Kein API-Schlüssel hinterlegt"
    let key = Binding(
      get: { quoteKeys[provider, default: ""] }, set: { quoteKeys[provider] = $0 })
    return ActionLine(
      symbol: "key", title: provider.title,
      detail: provider == .divvyDiary ? "Dividendenereignisse · \(status)" : status
    ) {
      SecureField(
        "API-Schlüssel für \(provider.title)", text: key,
        prompt: Text(configured ? "Neuer API-Schlüssel" : "API-Schlüssel")
      )
      .labelsHidden()
      .frame(width: 148)
      .onSubmit { saveQuoteKey(for: provider) }
      Button("Speichern") { saveQuoteKey(for: provider) }
        .accessibilityLabel("API-Schlüssel für \(provider.title) speichern")
        .disabled(WorkbenchFormat.trimmed(key.wrappedValue).isEmpty)
      if configured {
        Button("Entfernen") {
          if model.saveQuoteAPIKey("", provider: provider) { quoteKeys[provider] = nil }
        }
        .accessibilityLabel("API-Schlüssel für \(provider.title) entfernen")
      }
    }
  }

  private func saveQuoteKey(for provider: QuoteAPIProvider) {
    let key = WorkbenchFormat.trimmed(quoteKeys[provider, default: ""])
    guard !key.isEmpty else { return }
    if model.saveQuoteAPIKey(key, provider: provider) { quoteKeys[provider] = nil }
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
