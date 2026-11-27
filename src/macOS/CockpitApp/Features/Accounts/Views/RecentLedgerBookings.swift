import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import SwiftUI

struct RecentLedgerBookings: View {
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  let document: PortfolioDocument
  let stamp: DocumentStamp
  var scope: BookingJournalScope = .all
  let openJournal: () -> Void
  @State private var inspected: PortfolioCore.Transaction?

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(title: L10n.text("Recent transactions")) {
          Button(action: openJournal) {
            Label(L10n.text("Open all transactions"), systemImage: "arrow.up.right")
          }.accessibilityIdentifier("accounts.open-all-transactions")
        }
        RecentBookingRows(
          document: document, stamp: stamp, scope: scope, previewsLoading: previewsReportLoading
        ) { rows in
          if let rows {
            if rows.isEmpty {
              Text(L10n.text("No transactions yet")).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
              bookingGrid(rows)
            }
          } else {
            ReportTableLoading(titles: columns, rowCount: 4, rowHeight: 30)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    .accessibilityIdentifier("accounts.recent-transactions")
    .sheet(item: $inspected) { selection in
      VStack(alignment: .trailing, spacing: 12) {
        if let row = document.transactions.first(where: { $0.id == selection.id }) {
          TransactionInspector(transaction: row, document: document, scrolls: true)
            .frame(height: 360)
        } else {
          Label(L10n.text("Transaction is no longer available"), systemImage: "list.bullet.rectangle")
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Button(L10n.text("Close"), role: .cancel) { inspected = nil }
          .keyboardShortcut(.cancelAction)
      }
      .padding(WorkbenchStyle.panelInset)
      .frame(width: 450)
    }
    .onChange(of: stamp.identity) { _, _ in inspected = nil }
  }

  private var columns: [String] {
    [L10n.text("Date"), L10n.text("Transaction type")]
      + (scope == .all ? [L10n.text("Account / Portfolio")] : [])
      + [L10n.text("Amount")]
  }

  private func bookingGrid(_ rows: [PortfolioCore.Transaction]) -> some View {
    let owners = LedgerOwnerNames(document)
    let securities = Dictionary(
      document.securities.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
      GridRow {
        ForEach(columns, id: \.self) { title in
          Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .gridColumnAlignment(title == columns.last ? .trailing : .leading)
        }
      }.accessibilityHidden(true)
      Divider()
      ForEach(rows) { row in
        GridRow {
          Text(WorkbenchFormat.dayLabel(row.date)).monospacedDigit()
          VStack(alignment: .leading, spacing: 2) {
            Button(bookingLabel(row.type)) { inspected = row }
              .buttonStyle(.borderless)
              .accessibilityHint(L10n.text("Transaction details"))
            if let id = row.securityId, let name = securities[id] {
              Text(name).font(.caption).foregroundStyle(.secondary)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
          if scope == .all { Text(owners[row] ?? "—").foregroundStyle(.secondary) }
          FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        if row.id != rows.last?.id { Divider() }
      }
    }.font(.subheadline)
  }
}
