import AppContracts
import MarketDataState
import PortfolioCore
import SwiftUI

struct PhoneQuoteRefresh: View {
  @EnvironmentObject private var model: PhoneModel
  let securities: [Security]

  var body: some View {
    if securities.contains(where: { hasQuoteSource($0) }) || model.quoteUpdating || !model.quoteWarnings.isEmpty {
      PhoneCard {
        if model.quoteUpdating {
          ProgressView(
            L10n.text("Update quotes"), value: Double(model.quoteProgress), total: Double(model.quoteTotal))
            .padding(13)
          Button(L10n.text("Cancel"), role: .cancel) { model.cancelQuoteUpdate() }
            .padding([.horizontal, .bottom], 13)
        } else if securities.contains(where: { hasQuoteSource($0) }) {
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
        if !model.quoteWarnings.isEmpty {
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
