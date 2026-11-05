import PortfolioCore
import PortfolioMarketData
import SwiftUI

func canUpdateHistoricalQuotes(_ security: Security) -> Bool {
  guard let feed = security.feed, feed != "MANUAL" else { return false }
  return quoteProviders.contains { $0.0 == feed }
}

func canUpdateLatestQuote(_ security: Security) -> Bool {
  let feed = latestQuoteFeed(for: security)
  return canRequestLatestQuote(for: security) && latestQuoteProviders.contains { $0.0 == feed }
}

struct QuoteUpdateMenu: View {
  let historical: Bool
  let latest: Bool
  let disabled: Bool
  let update: (QuoteUpdateMode) -> Void

  var body: some View {
    Menu {
      Button("Historische und letzte Kurse") { update(.both) }.disabled(!historical || !latest)
      Divider()
      Button("Historische Kurse") { update(.historical) }.disabled(!historical)
      Button("Letzte Kurse") { update(.latest) }.disabled(!latest)
    } label: {
      Label("Kurse aktualisieren", systemImage: "arrow.clockwise")
    }.disabled(disabled)
  }
}

struct QuoteUpdateProgress: View {
  @ObservedObject var model: AppModel

  var body: some View {
    if model.quoteUpdating {
      Panel {
        HStack(spacing: 12) {
          ProgressView(value: Double(model.quoteProgress), total: Double(max(1, model.quoteTotal)))
            .accessibilityLabel("Kursabruf")
          Text("\(model.quoteProgress) von \(model.quoteTotal) Wertpapieren").font(.caption)
            .monospacedDigit()
          Button("Abbrechen", action: model.cancelQuoteUpdate)
        }.padding(12)
      }
    }
  }
}
