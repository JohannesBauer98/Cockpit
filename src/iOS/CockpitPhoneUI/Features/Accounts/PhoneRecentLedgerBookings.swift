import AppCharts
import AppContracts
import AppPresentation
import SwiftUI

struct PhoneRecentLedgerBookings: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  var scope: BookingJournalScope = .all
  let push: (PhoneRoute) -> Void

  var body: some View {
    PhoneSection(L10n.text("Recent transactions")) {
      RecentBookingRows(
        document: model.document, stamp: model.stamp, scope: scope,
        isPreview: model.isPreview, previewsLoading: previewsReportLoading
      ) { rows in
        if let rows {
          PhoneBookingRows(rows: rows, push: push, recentScope: scope)
        } else {
          PhoneCard {
            PhoneLoadingRows(count: 4, rowHeight: 54, loadingLabel: L10n.text("Loading transactions"))
          }
        }
      }
      PhoneAction(title: L10n.text("Open all transactions"), symbol: "arrow.up.right", prominent: false) {
        push(.journal(scope))
      }.accessibilityIdentifier("phone.ledger.open-transactions")
    }.accessibilityIdentifier("phone.ledger.recent-transactions")
  }
}
