import PortfolioCore
import SwiftUI

struct SecurityPositionsPanel: View {
  @ObservedObject var model: AppModel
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
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          "Bestände je Depot", "Alle Depots zum \(WorkbenchFormat.dayLabel(key.date))"
        ).padding([.horizontal, .top], 14)
        if completed != key {
          ProgressView("Bestände werden berechnet").frame(maxWidth: .infinity, minHeight: 80)
        } else if let failure {
          DataWarnings(title: "Bestände konnten nicht berechnet werden", messages: [failure])
            .padding([.horizontal, .bottom], 14)
        } else if let positions, !positions.holdings.isEmpty {
          holdingsTable(positions)
          DataWarnings(
            title: "Bewertungshinweise", messages: positions.holdings.flatMap(\.warnings)
          )
          .padding(.horizontal, 14)
        } else {
          EmptyPanel(
            "Keine offenen Bestände", "Zum Stichtag besteht keine Position in diesem Wertpapier.")
        }
      }
    }.task(id: key) { await load(key) }
  }

  @ViewBuilder private func holdingsTable(_ positions: SecurityLedgerPositions) -> some View {
    let owners = LedgerOwnerNames(model.document)
    let rows = positions.holdings.map { row in
      Position(holding: row, name: row.portfolioId.flatMap { owners[.portfolio($0)] } ?? "Depot")
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    Group {
      if positions.showsHistoricalCost {
        Table(rows) {
          positionColumns
          TableColumn("Einstand in \(positions.reportCurrency) (historisch)") {
            Text(positions.historicalCostText($0.holding)).monospacedDigit()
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
    TableColumn("Depot") { Text($0.name).lineLimit(1) }.width(min: 125)
    TableColumn("Stück") { Text(WorkbenchFormat.number($0.holding.shares)).monospacedDigit() }
      .width(min: 58, ideal: 86)
    TableColumn("Kurswert") {
      Text(WorkbenchFormat.money($0.holding.value, $0.holding.currency)).monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn("Einstand") {
      Text(WorkbenchFormat.money($0.holding.costBasis, $0.holding.currency)).monospacedDigit()
    }.width(min: 82, ideal: 110)
    TableColumn("Kursgewinn") {
      Text(WorkbenchFormat.money($0.holding.gain, $0.holding.currency)).monospacedDigit()
        .foregroundStyle(WorkbenchFormat.percentColor($0.holding.gainPercent))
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
        PanelTitle("Buchungen", "\(rows.count) Originalbuchungen aus allen Konten und Depots")
          .padding([.horizontal, .top], 14)
        if rows.isEmpty {
          EmptyPanel("Keine Buchungen", "Die Historie erscheint, sobald du eine Buchung erfasst.")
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
