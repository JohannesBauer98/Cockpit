import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import SwiftUI

struct PhoneQuoteRefresh: View {
  @EnvironmentObject private var model: PhoneModel
  let securities: [Security]

  var body: some View {
    let related = securities.contains { model.quoteSecurityIDs.contains($0.id) }
    let hasSource = securities.contains(where: { hasQuoteSource($0) })
    if hasSource || (related && (model.quoteUpdating || model.quoteStatus != nil || !model.quoteWarnings.isEmpty)) {
      PhoneCard {
        if model.quoteUpdating {
          ProgressView(
            L10n.text("Update quotes"), value: Double(model.quoteProgress), total: Double(model.quoteTotal))
            .padding(13)
          Button(L10n.text("Cancel"), role: .cancel) { model.cancelQuoteUpdate() }
            .padding([.horizontal, .bottom], 13)
        } else if hasSource {
          Menu {
            if securities.contains(where: { hasQuoteSource($0, mode: .historical) }) {
              Button(L10n.text("Historical quotes")) { model.updateQuotes(securities, mode: .historical) }
            }
            if securities.contains(where: { hasQuoteSource($0, mode: .latest) }) {
              Button(L10n.text("Latest quote")) { model.updateQuotes(securities, mode: .latest) }
            }
            if securities.contains(where: { hasQuoteSource($0, mode: .historical) })
              && securities.contains(where: { hasQuoteSource($0, mode: .latest) }) {
              Button(L10n.text("Historical and latest quotes")) { model.updateQuotes(securities, mode: .both) }
            }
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
