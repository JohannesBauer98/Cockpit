import AppContracts
import AppPresentation
import PortfolioMarketData
import SwiftUI

struct PhoneDividendRefresh: View {
  @EnvironmentObject private var model: PhoneModel
  let securityID: String?
  var selection: Set<String>? = nil
  @State private var hasKey = false

  private var canFetch: Bool {
    if let securityID {
      return model.security(securityID).map(canRequestDividendEvents(for:)) ?? false
    }
    return model.document.securities.contains {
      $0.retired != true && (selection?.contains($0.id) ?? true) && canRequestDividendEvents(for: $0)
    }
  }

  var body: some View {
    let eligible = canFetch
    if eligible || model.dividendUpdating {
      VStack(alignment: .leading, spacing: 8) {
        if model.dividendUpdating {
          PhoneCard {
            ProgressView(L10n.text("Fetch dividends"), value: Double(model.dividendProgress),
              total: Double(model.dividendTotal)).padding(13)
            Button(L10n.text("Cancel"), role: .cancel) { model.cancelDividendUpdate() }
              .padding([.horizontal, .bottom], 13)
          }
        } else if eligible && hasKey {
          PhoneAction(title: L10n.text("Fetch dividends"), symbol: "arrow.clockwise", prominent: false) {
            model.updateDividends(securityIDs: securityID.map { Set([$0]) } ?? selection)
          }.accessibilityIdentifier("phone.dividends.update")
          if let status = model.dividendStatus {
            Text(status).font(.footnote).foregroundStyle(.secondary)
          }
          if !model.dividendWarnings.isEmpty {
            FinancialContent(minHeight: 32) {
              PhoneMessages(title: L10n.text("Warnings"), messages: model.dividendWarnings,
                symbol: "exclamationmark.triangle")
            }
          }
        }
      }.task(id: eligible) {
        hasKey = eligible && model.dividendDownloads.hasKey()
      }
    }
  }
}
