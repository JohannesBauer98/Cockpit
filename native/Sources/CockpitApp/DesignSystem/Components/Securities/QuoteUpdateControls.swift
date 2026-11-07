import AppContracts
import AppInterface
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package let discontinuedPortfolioReportFeed = "PORTFOLIO-REPORT"

package func quoteProviderTitle(_ feed: String) -> String {
  if feed == discontinuedPortfolioReportFeed {
    return L10n.text("Portfolio Report (discontinued since 20 November 2025)")
  }
  return quoteProviders.first { $0.0 == feed }?.1 ?? L10n.text("Imported source %@", feed)
}

package func canUpdateHistoricalQuotes(_ security: Security) -> Bool {
  guard let feed = security.feed, feed != "MANUAL" else { return false }
  return quoteProviders.contains { $0.0 == feed }
}

package func canUpdateLatestQuote(_ security: Security) -> Bool {
  let feed = latestQuoteFeed(for: security)
  return canRequestLatestQuote(for: security) && latestQuoteProviders.contains { $0.0 == feed }
}

package struct QuoteUpdateMenu: View {
  package let historical: Bool
  package let latest: Bool
  package let disabled: Bool
  package var title = L10n.text("Update quotes")
  package let update: (QuoteUpdateMode) -> Void

  package var body: some View {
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

  package init(
    historical: Bool, latest: Bool, disabled: Bool, title: String = L10n.text("Update quotes"),
    update: @escaping (QuoteUpdateMode) -> Void
  ) {
    self.historical = historical
    self.latest = latest
    self.disabled = disabled
    self.title = title
    self.update = update
  }
}

package struct SelectionQuoteUpdateMenu: View {
  @ObservedObject package var model: FeatureModel
  package let securities: [Security]
  package let title: String

  package var body: some View {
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

  package init(model: FeatureModel, securities: [Security], title: String) {
    self.model = model
    self.securities = securities
    self.title = title
  }
}

package struct QuoteUpdateProgress: View {
  @ObservedObject package var model: FeatureModel

  package var body: some View {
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

  package init(model: FeatureModel) {
    self.model = model
  }
}
