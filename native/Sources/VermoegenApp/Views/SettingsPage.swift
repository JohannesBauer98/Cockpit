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
    PageTitle(
      L10n.text("Einstellungen"),
      L10n.text("Sprache, Basiswährung, Wechselkurse und Änderungsverlauf."))
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(L10n.text("Allgemein"), L10n.text("Einstellungen für alle Portfolios"))
        LanguageSettingRow()
        Divider()
        ActionLine(
          symbol: "eye", title: L10n.text("Inaktive Einträge anzeigen"),
          detail: L10n.text(
            "Blendet inaktive Wertpapiere, Konten und Depots in den gefilterten Ansichten ein.")
        ) {
          Toggle(L10n.text("Inaktive Einträge anzeigen"), isOn: $showsInactiveAssets)
            .toggleStyle(.switch)
            .labelsHidden()
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio", L10n.text("Basiswährung und lokaler Datenbestand"))
        ActionLine(
          symbol: "eurosign.circle", title: L10n.text("Basiswährung"),
          detail: L10n.text("Währung für die Gesamtbewertung deines Vermögens.")
        ) {
          TextField(L10n.text("Basiswährung"), text: $currency).labelsHidden().frame(width: 62)
          Button(L10n.text("Speichern"), action: saveCurrency).disabled(
            currency.uppercased() == model.document.baseCurrency)
        }
        Divider()
        ActionLine(
          symbol: "equal.circle", title: L10n.text("Einstandsmethode"),
          detail: L10n.text("Grundlage für Einstandswerte und Kursgewinne offener Positionen.")
        ) {
          Picker(L10n.text("Einstandsmethode"), selection: $model.costMethod) {
            Text("FIFO").tag("fifo")
            Text(L10n.text("Gleitender Durchschnitt")).tag("movingAverage")
          }.labelsHidden().frame(maxWidth: 210)
        }
        if let url = model.activeDatabaseURL {
          Divider()
          ActionLine(symbol: "externaldrive", title: model.projectName, detail: url.path) {
            Button(L10n.text("Im Finder zeigen")) {
              NSWorkspace.shared.activateFileViewerSelecting([url])
            }
          }
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Wechselkurse"),
          L10n.text("Historische Referenzkurse für Fremdwährungsbewertungen"))
        ActionLine(
          symbol: "globe.europe.africa", title: L10n.text("Europäische Zentralbank"),
          detail: rateDetail
        ) {
          if model.exchangeRatesUpdating {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("EZB-Kurse werden geladen"))
          }
          Button(action: model.updateExchangeRates) {
            Label(L10n.text("Wechselkurse aktualisieren"), systemImage: "arrow.clockwise")
          }.disabled(model.exchangeRatesUpdating)
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio Performance", L10n.text("Zugang zum Kursdienst"))
        ActionLine(
          symbol: "person.crop.circle",
          title: model.ppSignedIn ? L10n.text("Mit PP-ID angemeldet") : "PP-ID",
          detail:
            L10n.text(
              "Die Anmeldung öffnet deinen Browser. Vermögen speichert die Zugangsdaten im eigenen macOS-Schlüsselbundeintrag."
            )
        ) {
          if model.ppSigningIn {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("Browser-Anmeldung läuft"))
            Button(L10n.text("Anmeldung abbrechen"), action: model.cancelPPSignIn)
          } else if model.ppSignedIn {
            Button(L10n.text("Abmelden"), action: model.signOutOfPP)
          } else {
            Button(L10n.text("Mit PP-ID anmelden …"), action: model.signInToPP)
          }
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Datenanbieter"),
          L10n.text("API-Schlüssel für Kurse und Dividenden im macOS-Schlüsselbund"))
        ForEach(QuoteAPIProvider.allCases) { provider in
          Divider()
          quoteKeyRow(provider)
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Änderungsverlauf"),
          subtitle: L10n.text("Letzte Änderungen am geöffneten Portfolio")
        )
        {
          Button {
            undo = true
          } label: {
            Label(L10n.text("Rückgängig …"), systemImage: "arrow.uturn.backward")
          }.disabled(model.history.isEmpty)
        }.padding([.horizontal, .top], 14)
        if model.history.isEmpty {
          EmptyPanel(
            L10n.text("Noch keine Änderungen"),
            L10n.text("Gespeicherte Änderungen erscheinen hier."),
            symbol: "clock.arrow.circlepath")
        } else {
          Table(model.history) {
            TableColumn(L10n.text("Änderung")) { row in
              FinancialValue(L10n.text(row.description))
            }.width(min: 140)
            TableColumn(L10n.text("Zeitpunkt")) { row in
              let date = ISO8601DateFormatter().date(from: row.createdAt)
              Text(
                date?.formatted(
                  .dateTime.day().month().year().hour().minute().locale(AppLanguage.current.locale))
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
        L10n.text("Letzte Änderung rückgängig machen?"), isPresented: $undo,
        titleVisibility: .visible
      ) {
        Button(L10n.text("Rückgängig machen"), role: .destructive, action: model.undo)
        Button(L10n.text("Abbrechen"), role: .cancel) {}
      } message: {
        Text(
          (hidesFinancialValues ? nil : model.history.first.map { L10n.text($0.description) })
            ?? L10n.text("Das Portfolio wird auf den vorherigen Stand zurückgesetzt."))
      }
  }

  private func quoteKeyRow(_ provider: QuoteAPIProvider) -> some View {
    let configured = model.configuredQuoteProviders.contains(provider.rawValue)
    let status =
      configured
      ? L10n.text("API-Schlüssel hinterlegt") : L10n.text("Kein API-Schlüssel hinterlegt")
    let key = Binding(
      get: { quoteKeys[provider, default: ""] }, set: { quoteKeys[provider] = $0 })
    return ActionLine(
      symbol: "key", title: provider.title,
      detail: provider == .divvyDiary ? L10n.text("Dividendenereignisse · %@", status) : status
    ) {
      SecureField(
        L10n.text("API-Schlüssel für %@", provider.title), text: key,
        prompt: Text(configured ? L10n.text("Neuer API-Schlüssel") : L10n.text("API-Schlüssel"))
      )
      .labelsHidden()
      .frame(width: 148)
      .onSubmit { saveQuoteKey(for: provider) }
      Button(L10n.text("Speichern")) { saveQuoteKey(for: provider) }
        .accessibilityLabel(L10n.text("API-Schlüssel für %@ speichern", provider.title))
        .disabled(WorkbenchFormat.trimmed(key.wrappedValue).isEmpty)
      if configured {
        Button(L10n.text("Entfernen")) {
          if model.saveQuoteAPIKey("", provider: provider) { quoteKeys[provider] = nil }
        }
        .accessibilityLabel(L10n.text("API-Schlüssel für %@ entfernen", provider.title))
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
      return L10n.text("Für das Portfolio sind noch keine Referenzkurse gespeichert.")
    }
    let currencies = Set(rates.map(\.currency)).sorted().joined(separator: ", ")
    let dates = rates.map(\.date)
    return
      L10n.text(
        "%@ · %@ bis %@", currencies, WorkbenchFormat.dayLabel(dates.min()),
        WorkbenchFormat.dayLabel(dates.max()))
  }

  private func saveCurrency() {
    model.updateDocument("Basiswährung gespeichert") { document in
      document.baseCurrency = try WorkbenchFormat.validatedCurrency(currency)
    }
  }
}
