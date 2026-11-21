import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

/// Original transaction details shared by the journal and report previews.
package struct TransactionInspector: View {
  package let transaction: PortfolioCore.Transaction
  package let document: PortfolioDocument
  private let edit: ((PortfolioCore.Transaction) -> Void)?
  private let scrolls: Bool

  package init(
    transaction: PortfolioCore.Transaction, document: PortfolioDocument,
    scrolls: Bool = false, edit: ((PortfolioCore.Transaction) -> Void)? = nil
  ) {
    self.transaction = transaction
    self.document = document
    self.scrolls = scrolls
    self.edit = edit
  }

  package var body: some View {
    let labels = BookingImportLabels(document)
    let security = document.securities.first { $0.id == transaction.securityId }
    let owner = labels.owner(transaction)
    let type = bookingLabel(transaction.type)
    let linked = document.transactions.filter {
      $0.id != transaction.id && transaction.crossEntryId != nil
        && $0.crossEntryId == transaction.crossEntryId
    }
    InspectorPanel(
      scrolls: scrolls, actionTitle: L10n.text("Edit …"),
      action: edit.map { edit in { edit(transaction) } }
    ) {
      HStack(alignment: .top, spacing: 10) {
        if let security {
          SymbolTile(name: security.name, code: security.ticker)
        } else {
          Image(systemName: "list.bullet.rectangle")
            .foregroundStyle(WorkbenchStyle.teal).frame(width: 34, height: 34)
            .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 7) {
          PanelTitle(security?.name ?? owner, security == nil ? nil : owner)
          StatusPill(active: true, title: type)
        }
      }
      InspectorSummary {
        InspectorMetric(L10n.text("Amount")) {
          FinancialValue(WorkbenchFormat.money(transaction.amount, transaction.currency))
        }
        if transaction.securityId != nil {
          Divider()
          InspectorMetric(L10n.text("Shares")) {
            FinancialValue(WorkbenchFormat.number(transaction.shares)).monospacedDigit()
          }
        }
      }
      VStack(alignment: .leading, spacing: 7) {
        PanelTitle(L10n.text("Transaction details"))
        InspectorValueRow(L10n.text("Date")) {
          let date = WorkbenchFormat.dayLabel(transaction.date)
          let time = WorkbenchFormat.transactionTime(transaction.date)
          Text(time.isEmpty ? date : date + " · " + time)
        }
        if security != nil {
          InspectorValueRow(L10n.text("Account / Portfolio")) { Text(owner) }
        }
        if !transaction.units.isEmpty {
          ForEach(Array(transaction.units.enumerated()), id: \.offset) { _, unit in
            InspectorValueRow(unit.type == "FEE" ? L10n.text("Fee")
              : unit.type == "TAX" ? L10n.text("Tax")
              : unit.type == "GROSS_VALUE" ? L10n.text("Gross Amount") : unit.type) {
              FinancialValue(WorkbenchFormat.money(unit.amount, unit.currency))
            }
            if let amount = unit.forexAmount, let currency = unit.forexCurrency {
              InspectorValueRow(L10n.text("Original amount")) {
                FinancialValue(WorkbenchFormat.money(amount, currency))
              }
            }
          }
        }
        if let note = transaction.note, !note.isEmpty {
          FinancialValue(note).font(.caption).textSelection(.enabled)
        }
      }
      if !linked.isEmpty {
        Divider()
        VStack(alignment: .leading, spacing: 7) {
          PanelTitle(L10n.text("Linked transactions"))
          ForEach(linked) { row in
            linkedRow(row, owner: labels.owner(row))
          }
        }
      }
    }.accessibilityIdentifier("transaction-selection-inspector")
  }

  private func linkedRow(_ row: PortfolioCore.Transaction, owner: String) -> some View {
    let shape = RoundedRectangle(cornerRadius: 7)
    return HStack(spacing: 8) {
      Image(systemName: row.ownerType == "portfolio" ? "briefcase" : "building.columns")
        .foregroundStyle(WorkbenchStyle.teal).frame(width: 27, height: 27)
        .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(owner).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
        Text(bookingLabel(row.type)).font(.caption).foregroundStyle(.secondary)
      }
      Spacer(minLength: 4)
      FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
    }
    .padding(7)
    .overlay { shape.strokeBorder(WorkbenchStyle.panelBorder).accessibilityHidden(true) }
    .accessibilityElement(children: .combine)
  }
}

