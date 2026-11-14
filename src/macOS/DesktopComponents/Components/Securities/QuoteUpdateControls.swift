import DesignSystem
import AppContracts
import AppInterface
import MarketDataState
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct QuoteUpdateMenu: View {
  package let historical: Bool
  package let latest: Bool
  package let disabled: Bool
  package var title = L10n.text("Update quotes")
  package let update: (QuoteUpdateMode) -> Void
  private let compact: Bool

  package var body: some View {
    if compact {
      menu.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(title)
    } else {
      menu
    }
  }

  private var menu: some View {
    Menu {
      Button(L10n.text("Historical and latest quotes")) { update(.both) }.disabled(
        !historical || !latest)
      Divider()
      Button(L10n.text("Historical Quotes")) { update(.historical) }.disabled(!historical)
      Button(L10n.text("Latest quotes")) { update(.latest) }.disabled(!latest)
    } label: {
      if compact {
        ChartControlLabel(title, symbol: "arrow.clockwise", menu: true)
      } else {
        Label(title, systemImage: "arrow.clockwise")
      }
    }.disabled(disabled)
  }

  package init(
    historical: Bool, latest: Bool, disabled: Bool, title: String = L10n.text("Update quotes"),
    compact: Bool = false,
    update: @escaping (QuoteUpdateMode) -> Void
  ) {
    self.historical = historical
    self.latest = latest
    self.disabled = disabled
    self.title = title
    self.compact = compact
    self.update = update
  }
}

package struct SelectionQuoteUpdateMenu: View {
  @ObservedObject package var model: FeatureModel
  package let securities: [Security]
  package let title: String
  private let compact: Bool

  package var body: some View {
    let historical = securities.filter(canUpdateHistoricalQuotes)
    let latest = securities.filter(canUpdateLatestQuote)
    if !historical.isEmpty || !latest.isEmpty {
      QuoteUpdateMenu(
        historical: !historical.isEmpty, latest: !latest.isEmpty,
        disabled: model.busy || model.quoteUpdating, title: title, compact: compact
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

  package init(model: FeatureModel, securities: [Security], title: String, compact: Bool = false) {
    self.model = model
    self.securities = securities
    self.title = title
    self.compact = compact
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
