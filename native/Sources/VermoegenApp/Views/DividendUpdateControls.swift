import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct DividendUpdateMenu: View {
  @ObservedObject var model: AppModel
  let selection: [Security]

  var body: some View {
    let selected = selection.filter(canRequestDividendEvents(for:))
    let active = model.document.securities.filter {
      $0.retired != true && canRequestDividendEvents(for: $0)
    }
    if !active.isEmpty || !selected.isEmpty {
      Menu {
        if model.configuredQuoteProviders.contains(QuoteAPIProvider.divvyDiary.rawValue) {
          Button(L10n.text("Auswahl aktualisieren (%@)", String(selected.count))) {
            model.updateDividends(securityIds: Set(selected.map(\.id)))
          }.disabled(selected.isEmpty)
          Button(L10n.text("Alle aktiven Titel mit ISIN (%@)", String(active.count))) {
            model.updateDividends()
          }.disabled(active.isEmpty)
        } else {
          Button(L10n.text("DivvyDiary-Schlüssel hinterlegen …")) { model.selection = .settings }
        }
      } label: {
        Label(L10n.text("Dividenden"), systemImage: "calendar.badge.clock")
      }.disabled(model.dividendUpdating)
        .help(L10n.text("Dividendenereignisse bei DivvyDiary abrufen"))
    }
  }
}

struct DividendUpdateStatus: View {
  @ObservedObject var model: AppModel

  var body: some View {
    if model.dividendUpdating {
      HStack(spacing: 12) {
        ProgressView(
          value: Double(model.dividendProgress), total: Double(max(1, model.dividendTotal))
        ).accessibilityLabel(L10n.text("Dividendenabruf"))
        Text(
          L10n.text(
            "%@ von %@ Wertpapieren", String(model.dividendProgress), String(model.dividendTotal))
        )
        .font(.caption).monospacedDigit()
        Button(L10n.text("Abbrechen"), action: model.cancelDividendUpdate)
      }
    }
    DataWarnings(title: L10n.text("Hinweise zum Dividendenabruf"), messages: model.dividendWarnings)
  }
}
