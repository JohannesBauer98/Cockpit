import AppContracts
import AppPresentation
import PortfolioMarketData
import SwiftUI

struct PhoneDividendRefresh: View {
  @EnvironmentObject private var model: PhoneModel
  let securityID: String?
  var selection: Set<String>? = nil
  let push: (PhoneRoute) -> Void

  private var canFetch: Bool {
    if let securityID {
      return model.security(securityID).map(canRequestDividendEvents(for:)) ?? false
    }
    return model.document.securities.contains {
      $0.retired != true && (selection?.contains($0.id) ?? true) && canRequestDividendEvents(for: $0)
    }
  }

  var body: some View {
    if model.dividendUpdating {
      PhoneCard {
        ProgressView(L10n.text("Fetch dividends"), value: Double(model.dividendProgress),
          total: Double(model.dividendTotal)).padding(13)
        Button(L10n.text("Cancel"), role: .cancel) { model.cancelDividendUpdate() }
          .padding([.horizontal, .bottom], 13)
      }
    } else if canFetch {
      if model.dividendDownloads.hasKey() {
        PhoneAction(title: L10n.text("Fetch dividends"), symbol: "arrow.clockwise", prominent: false) {
          model.updateDividends(securityIDs: securityID.map { Set([$0]) } ?? selection)
        }.accessibilityIdentifier("phone.dividends.update")
      } else {
        PhoneAction(title: L10n.text("Add DivvyDiary key …"), symbol: "key", prominent: false) {
          push(.apiKeys)
        }
      }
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
  }
}
