import DesignSystem
import AppContracts
import AppInterface
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct DividendUpdateMenu: View {
  @ObservedObject package var model: FeatureModel
  package let selection: [Security]

  package var body: some View {
    let selected = selection.filter(canRequestDividendEvents(for:))
    let active = model.document.securities.filter {
      $0.retired != true && canRequestDividendEvents(for: $0)
    }
    if !active.isEmpty || !selected.isEmpty {
      Menu {
        if model.configuredQuoteProviders.contains(QuoteAPIProvider.divvyDiary.rawValue) {
          Button(L10n.text("Update selection (%@)", String(selected.count))) {
            model.updateDividends(securityIds: Set(selected.map(\.id)))
          }.disabled(selected.isEmpty)
          Button(L10n.text("All active securities with an ISIN (%@)", String(active.count))) {
            model.updateDividends()
          }.disabled(active.isEmpty)
        } else {
          Button(L10n.text("Add DivvyDiary key …")) { model.selection = .settings }
        }
      } label: {
        Label(L10n.text("Dividends"), systemImage: "calendar.badge.clock")
      }.disabled(model.dividendUpdating)
        .help(L10n.text("Fetch dividend events from DivvyDiary"))
    }
  }

  package init(model: FeatureModel, selection: [Security]) {
    self.model = model
    self.selection = selection
  }
}

package struct DividendUpdateStatus: View {
  @ObservedObject package var model: FeatureModel

  package var body: some View {
    if model.dividendUpdating {
      HStack(spacing: 12) {
        ProgressView(
          value: Double(model.dividendProgress), total: Double(max(1, model.dividendTotal))
        ).accessibilityLabel(L10n.text("Fetching dividends"))
        Text(
          L10n.text(
            "%@ of %@ securities", String(model.dividendProgress), String(model.dividendTotal))
        )
        .font(.caption).monospacedDigit()
        Button(L10n.text("Cancel"), action: model.cancelDividendUpdate)
      }
    }
    DataWarnings(title: L10n.text("Dividend update notes"), messages: model.dividendWarnings)
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}
