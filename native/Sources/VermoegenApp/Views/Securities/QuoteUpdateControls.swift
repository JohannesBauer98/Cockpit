import PortfolioCore
import PortfolioMarketData
import SwiftUI

let discontinuedPortfolioReportFeed = "PORTFOLIO-REPORT"

func quoteProviderTitle(_ feed: String) -> String {
  if feed == discontinuedPortfolioReportFeed {
    return L10n.text("Portfolio Report (discontinued since 20 November 2025)")
  }
  return quoteProviders.first { $0.0 == feed }?.1 ?? L10n.text("Imported source %@", feed)
}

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
  var title = L10n.text("Update quotes")
  let update: (QuoteUpdateMode) -> Void

  var body: some View {
    Menu {
      Button(L10n.text("Historical and latest quotes")) { update(.both) }.disabled(
        !historical || !latest)
      Divider()
      Button(L10n.text("Historical Quotes")) { update(.historical) }.disabled(!historical)
      Button(L10n.text("Latest quotes")) { update(.latest) }.disabled(!latest)
    } label: {
      Label(title, systemImage: "arrow.clockwise")
    }.disabled(disabled)
  }
}

struct SelectionQuoteUpdateMenu: View {
  @ObservedObject var model: AppModel
  let securities: [Security]
  let title: String

  var body: some View {
    let historical = securities.filter(canUpdateHistoricalQuotes)
    let latest = securities.filter(canUpdateLatestQuote)
    if !historical.isEmpty || !latest.isEmpty {
      QuoteUpdateMenu(
        historical: !historical.isEmpty, latest: !latest.isEmpty,
        disabled: model.busy || model.quoteUpdating, title: title
      ) { mode in
        let candidates: [Security]
        switch mode {
        case .historical: candidates = historical
        case .latest: candidates = latest
        case .both: candidates = historical + latest
        }
        model.updateQuotes(securityIds: Set(candidates.map(\.id)), mode: mode)
      }
    }
  }
}

struct QuoteUpdateProgress: View {
  @ObservedObject var model: AppModel

  var body: some View {
    if model.quoteUpdating {
      Panel {
        HStack(spacing: 12) {
          ProgressView(value: Double(model.quoteProgress), total: Double(max(1, model.quoteTotal)))
            .accessibilityLabel(L10n.text("Fetching quotes"))
          Text(
            L10n.text(
              "%@ of %@ securities", String(model.quoteProgress), String(model.quoteTotal))
          ).font(.caption)
            .monospacedDigit()
          Button(L10n.text("Cancel"), action: model.cancelQuoteUpdate)
        }.padding(12)
      }
    }
  }
}
