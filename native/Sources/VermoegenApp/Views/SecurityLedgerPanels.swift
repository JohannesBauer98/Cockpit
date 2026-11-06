import PortfolioCore
import SwiftUI

struct SecurityPositionsPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  let security: Security
  @State private var completed: Key?
  @State private var positions: SecurityLedgerPositions?
  @State private var failure: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let securityId: String
    let date: String
    let costMethod: String
  }

  private struct Position: Identifiable {
    var id: String { holding.portfolioId ?? "" }
    let holding: Holding
    let name: String
  }

  private var key: Key {
    Key(
      document: DocumentStamp(model), securityId: security.id,
      date: model.options.date, costMethod: model.costMethod)
  }

  var body: some View {
    let key = key
    let portfolios = visibility.visiblePortfolioIDs(in: model.document)
    let holdings = positions?.holdings.filter { $0.portfolioId.map(portfolios.contains) ?? true } ?? []
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Bestände je Depot"),
          L10n.text("Bestände zum %@", WorkbenchFormat.dayLabel(key.date))
        ).padding([.horizontal, .top], 14)
        if completed != key {
          ProgressView(L10n.text("Bestände werden berechnet")).frame(
            maxWidth: .infinity, minHeight: 80)
        } else if let failure {
          DataWarnings(
            title: L10n.text("Bestände konnten nicht berechnet werden"), messages: [failure]
          )
          .padding([.horizontal, .bottom], 14)
        } else if let positions, !holdings.isEmpty {
          holdingsTable(positions, holdings: holdings)
          DataWarnings(
            title: L10n.text("Bewertungshinweise"), messages: holdings.flatMap(\.warnings)
          )
          .padding(.horizontal, 14)
        } else {
          EmptyPanel(
            L10n.text("Keine sichtbaren Bestände"),
            L10n.text("Prüfe den Stichtag oder blende inaktive Depots unter Einstellungen → Allgemein ein."))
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
      Position(holding: row, name: row.portfolioId.flatMap { names[$0] } ?? L10n.text("Depot"))
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    Group {
      if positions.showsHistoricalCost {
        Table(rows) {
          positionColumns
          TableColumn(L10n.text("Einstand in %@ (historisch)", positions.reportCurrency)) {
            FinancialValue(positions.historicalCostText($0.holding)).monospacedDigit()
          }.width(min: 150, ideal: 180)
        }
      } else {
        Table(rows) { positionColumns }
      }
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(rows.count, maxHeight: 240))
  }

  @TableColumnBuilder<Position, Never>
  private var positionColumns: some TableColumnContent<Position, Never> {
    TableColumn(L10n.text("Depot")) { Text($0.name).lineLimit(1) }.width(min: 125)
    TableColumn(L10n.text("Stück")) {
      FinancialValue(WorkbenchFormat.number($0.holding.shares)).monospacedDigit()
    }.width(min: 58, ideal: 86)
    TableColumn(L10n.text("Kurswert")) {
      FinancialValue(WorkbenchFormat.money($0.holding.value, $0.holding.currency)).monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn(L10n.text("Einstand")) {
      FinancialValue(WorkbenchFormat.money($0.holding.costBasis, $0.holding.currency)).monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn(L10n.text("Kursgewinn")) {
      FinancialValue(WorkbenchFormat.money($0.holding.gain, $0.holding.currency)).monospacedDigit()
        .foregroundStyle(
          hidesFinancialValues ? .secondary : WorkbenchFormat.percentColor($0.holding.gainPercent))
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
}

struct SecurityBookingHistory: View {
  @ObservedObject var model: AppModel
  let security: Security
  let edit: (NativeEditor) -> Void

  var body: some View {
    let rows = securityLedgerBookings(security.id, document: model.document)
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Buchungen"),
          L10n.text("%@ Originalbuchungen aus allen Konten und Depots", String(rows.count))
        )
        .padding([.horizontal, .top], 14)
        if rows.isEmpty {
          EmptyPanel(
            L10n.text("Keine Buchungen"),
            L10n.text("Die Historie erscheint, sobald du eine Buchung erfasst."))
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
}
