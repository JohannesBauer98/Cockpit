import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import SwiftUI

struct PhoneQuoteRefresh: View {
  @EnvironmentObject private var model: PhoneModel
  let securities: [Security]
  var showsAction = true

  var body: some View {
    let related = securities.contains { !$0.skipsQuoteUpdates && model.quoteSecurityIDs.contains($0.id) }
    let hasSource = securities.contains(where: { hasQuoteSource($0) })
    if (showsAction && hasSource)
      || (related && (model.quoteUpdating || model.quoteStatus != nil || !model.quoteWarnings.isEmpty))
    {
      PhoneCard {
        if model.quoteUpdating {
          ProgressView(
            L10n.text("Update quotes"), value: Double(model.quoteProgress), total: Double(model.quoteTotal))
            .padding(13)
          Button(L10n.text("Cancel"), role: .cancel) { model.cancelQuoteUpdate() }
            .padding([.horizontal, .bottom], 13)
        } else if showsAction && hasSource {
          Menu {
            PhoneQuoteUpdateOptions(securities: securities) { model.updateQuotes(securities, mode: $0) }
          } label: {
            PhoneRow(title: L10n.text("Update quotes"), symbol: "arrow.clockwise", next: true)
          }.accessibilityIdentifier("phone.quotes.update")
        }
        if related, let status = model.quoteStatus {
          Text(status).font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
        }
        if related && !model.quoteWarnings.isEmpty {
          FinancialContent(minHeight: 32) {
            DisclosureGroup(L10n.text("Warnings")) {
              ForEach(Array(model.quoteWarnings.enumerated()), id: \.offset) { item in
                Text(item.element).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.vertical, 4)
              }
            }.padding(13)
          }
        }
      }
    }
  }
}

struct PhoneQuoteUpdateOptions: View {
  let securities: [Security]
  let update: (QuoteUpdateMode) -> Void

  var body: some View {
    let historical = securities.contains { hasQuoteSource($0, mode: .historical) }
    let latest = securities.contains { hasQuoteSource($0, mode: .latest) }
    if historical { Button(L10n.text("Historical quotes")) { update(.historical) } }
    if latest { Button(L10n.text("Latest quote")) { update(.latest) } }
    if historical && latest {
      Button(L10n.text("Historical and latest quotes")) { update(.both) }
    }
  }
}

struct PhoneQuoteRefreshPage: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var selection = Scope.portfolio

  private enum Scope: Hashable {
    case portfolio, watchlist(String), security(String)
  }

  var body: some View {
    let eligible = model.document.securities.filter { hasQuoteSource($0) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    let eligibleIDs = Set(eligible.map(\.id))
    let watchlists = model.document.watchlists.filter { !eligibleIDs.isDisjoint(with: $0.securityIds) }
    let securities: [Security] = switch selection {
    case .portfolio: eligible.filter { $0.retired != true }
    case .watchlist(let id):
      eligible.filter { model.document.watchlists.first { $0.id == id }?.securityIds.contains($0.id) == true }
    case .security(let id): eligible.filter { $0.id == id }
    }
    let running = model.document.securities.filter { model.quoteSecurityIDs.contains($0.id) }
    PhoneCard {
      Picker(L10n.text("Quote update scope"), selection: $selection) {
        Text(L10n.text("Entire Portfolio")).tag(Scope.portfolio)
        if !watchlists.isEmpty {
          Section(L10n.text("Watchlists")) {
            ForEach(watchlists) { Text($0.name).tag(Scope.watchlist($0.id)) }
          }
        }
        if !eligible.isEmpty {
          Section(L10n.text("Securities")) {
            ForEach(eligible) { Text($0.name).tag(Scope.security($0.id)) }
          }
        }
      }.pickerStyle(.menu).phoneControlRow()
        .disabled(model.quoteUpdating)
        .accessibilityIdentifier("phone.quotes.scope")
    }
    if !securities.isEmpty || model.quoteUpdating {
      PhoneQuoteRefresh(securities: model.quoteUpdating ? running : securities)
    } else {
      PhoneEmpty(title: L10n.text("No configured quote sources"), symbol: "chart.line.uptrend.xyaxis")
    }
  }
}
