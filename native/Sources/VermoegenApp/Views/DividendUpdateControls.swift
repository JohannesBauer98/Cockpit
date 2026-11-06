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
          Button("Auswahl aktualisieren (\(selected.count))") {
            model.updateDividends(securityIds: Set(selected.map(\.id)))
          }.disabled(selected.isEmpty)
          Button("Alle aktiven Titel mit ISIN (\(active.count))") {
            model.updateDividends()
          }.disabled(active.isEmpty)
        } else {
          Button("DivvyDiary-Schlüssel hinterlegen …") { model.selection = .settings }
        }
      } label: {
        Label("Dividenden", systemImage: "calendar.badge.clock")
      }.disabled(model.dividendUpdating)
        .help("Dividendenereignisse bei DivvyDiary abrufen")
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
        ).accessibilityLabel("Dividendenabruf")
        Text("\(model.dividendProgress) von \(model.dividendTotal) Wertpapieren")
          .font(.caption).monospacedDigit()
        Button("Abbrechen", action: model.cancelDividendUpdate)
      }
    }
    DataWarnings(title: "Hinweise zum Dividendenabruf", messages: model.dividendWarnings)
  }
}
