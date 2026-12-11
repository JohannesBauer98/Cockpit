import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

package struct SecurityPositionsPanel: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  package let security: Security
  @State private var completed: Key?
  @State private var positions: SecurityLedgerPositions?
  @State private var failure: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let securityId: String
    let date: String
    let costMethod: String
  }

  struct Position: Identifiable {
    var id: String { holding.portfolioId ?? "" }
    let holding: Holding
    let name: String
  }

  private var key: Key {
    Key(
      document: DocumentStamp(model), securityId: security.id,
      date: model.options.date, costMethod: model.costMethod)
  }

  package var body: some View {
    let key = key
    let portfolios = visibility.visiblePortfolioIDs(in: model.document)
    let holdings =
      positions?.holdings.filter { $0.portfolioId.map(portfolios.contains) ?? true } ?? []
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Holdings by Portfolio"),
          L10n.text("Holdings as of %@", WorkbenchFormat.dayLabel(key.date))
        ).padding([.horizontal, .top], 14)
        if previewsReportLoading || completed != key {
          ReportTableLoading(titles: [L10n.text("Portfolio"), L10n.text("Shares"),
            L10n.text("Market value"), L10n.text("Cost Basis"), L10n.text("Capital Gain")],
            rowCount: 4, rowHeight: 30, maxHeight: 240)
        } else if let failure {
          DataWarnings(
            title: L10n.text("Could not calculate holdings"), messages: [failure]
          )
          .padding([.horizontal, .bottom], 14)
        } else if let positions, !holdings.isEmpty {
          holdingsTable(positions, holdings: holdings)
          DataWarnings(
            title: L10n.text("Valuation Notes"), messages: holdings.flatMap(\.warnings)
          )
          .padding(.horizontal, 14)
        } else {
          EmptyPanel(
            L10n.text("No visible holdings"),
            L10n.text(
              "Check the valuation date or show inactive portfolios under Settings → General."))
        }
      }
    }.task(id: key) { await load(key) }
  }

  @ViewBuilder private func holdingsTable(_ positions: SecurityLedgerPositions, holdings: [Holding])
    -> some View
  {
    let names = Dictionary(
      model.document.portfolios.map { ($0.id, assetStatusLabel($0.name, retired: $0.retired)) },
      uniquingKeysWith: { first, _ in first })
    let rows = holdings.map { row in
      Position(holding: row, name: row.portfolioId.flatMap { names[$0] } ?? L10n.text("Portfolio"))
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    Group {
      if positions.showsHistoricalCost {
        SortableTable(rows) { sort in
          Self.positionColumns(sort, hidesFinancialValues: hidesFinancialValues)
          TableColumn(
            L10n.text("Cost basis in %@ (historical)", positions.reportCurrency),
            sortUsing: sort.decimal(
              "historical",
              {
                $0.holding.currency == positions.reportCurrency
                  ? nil : $0.holding.costBasisInReportCurrency
              })
          ) {
            FinancialValue(positions.historicalCostText($0.holding)).monospacedDigit()
          }.width(min: 150, ideal: 180)
        }
      } else {
        SortableTable(rows) { sort in
          Self.positionColumns(sort, hidesFinancialValues: hidesFinancialValues)
        }
      }
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(rows.count, maxHeight: 240))
  }

  @TableColumnBuilder<Position, TableColumnSort<Position>>
  static func positionColumns(_ sort: TableSortCatalog<Position>, hidesFinancialValues: Bool)
    -> some TableColumnContent<Position, TableColumnSort<Position>>
  {
    TableColumn(L10n.text("Portfolio"), sortUsing: sort.text("portfolio", { $0.name })) {
      Text($0.name).lineLimit(1)
    }.width(min: 125)
    TableColumn(
      L10n.text("Shares"),
      sortUsing: sort.decimal("shares", financial: false, { $0.holding.shares })
    ) {
      Text(WorkbenchFormat.number($0.holding.shares)).monospacedDigit()
    }.width(min: 58, ideal: 86)
    TableColumn(L10n.text("Market value"), sortUsing: sort.decimal("value", { $0.holding.value })) {
      FinancialValue(WorkbenchFormat.money($0.holding.value, $0.holding.currency)).monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn(L10n.text("Cost Basis"), sortUsing: sort.decimal("cost", { $0.holding.costBasis }))
    {
      FinancialValue(WorkbenchFormat.money($0.holding.costBasis, $0.holding.currency))
        .monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn(L10n.text("Capital Gain"), sortUsing: sort.decimal("gain", { $0.holding.gain })) {
      FinancialValue(WorkbenchFormat.money($0.holding.gain, $0.holding.currency))
        .monospacedDigit()
        .foregroundStyle(
          hidesFinancialValues ? .primary : WorkbenchFormat.percentColor($0.holding.gainPercent))
    }.width(min: 88, ideal: 120)
  }

  private func load(_ key: Key) async {
    let document = model.document
    do {
      let result = try await calculateReport {
        try securityLedgerPositions(
          key.securityId, document: document, date: key.date, costMethod: key.costMethod)
      }
      guard !Task.isCancelled, key == self.key else { return }
      positions = result
      failure = nil
    } catch {
      guard !Task.isCancelled, key == self.key else { return }
      positions = nil
      failure = error.localizedDescription
    }
    completed = key
  }

  package init(model: FeatureModel, security: Security) {
    self.model = model
    self.security = security
  }
}

package struct SecurityBookingHistory: View {
  @ObservedObject package var model: FeatureModel
  package let security: Security
  package let edit: (NativeEditor) -> Void

  package var body: some View {
    let rows = securityLedgerBookings(security.id, document: model.document)
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Transactions"),
          L10n.text(
            "Original transactions across all accounts and portfolios: %@", String(rows.count))
        )
        .padding([.horizontal, .top], 14)
        if rows.isEmpty {
          EmptyPanel(
            L10n.text("No transactions"),
            L10n.text("The history appears once you add a transaction."))
        } else {
          BookingTable(rows: rows, document: model.document) { row in
            if let original = originalReportBooking(row, in: model.document) {
              edit(.transaction(editableTransaction(original, in: model.document)))
            }
          }
        }
      }
    }
  }

  package init(model: FeatureModel, security: Security, edit: @escaping (NativeEditor) -> Void) {
    self.model = model
    self.security = security
    self.edit = edit
  }
}
