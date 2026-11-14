import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

/// Read-only context shared by journal, report and import workbenches.
package struct TransactionInspector: View {
  package let transaction: PortfolioCore.Transaction
  package let document: PortfolioDocument
  package var edit: ((PortfolioCore.Transaction) -> Void)?

  package init(
    transaction: PortfolioCore.Transaction, document: PortfolioDocument,
    edit: ((PortfolioCore.Transaction) -> Void)? = nil
  ) {
    self.transaction = transaction
    self.document = document
    self.edit = edit
  }

  package var body: some View {
    let labels = BookingImportLabels(document)
    let linked = document.transactions.filter {
      $0.id != transaction.id && transaction.crossEntryId != nil
        && $0.crossEntryId == transaction.crossEntryId
    }
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(L10n.text("Transaction details"))
        Text(bookingLabel(transaction.type)).font(.headline)
        FinancialValue(WorkbenchFormat.money(transaction.amount, transaction.currency))
          .font(.title2.weight(.semibold)).monospacedDigit()
        LabeledContent(L10n.text("Date"), value: WorkbenchFormat.dayLabel(transaction.date))
        LabeledContent(L10n.text("Account / Portfolio"), value: labels.owner(transaction))
        if transaction.securityId != nil {
          Text(labels.security(transaction.securityId)).fontWeight(.medium)
          LabeledContent(L10n.text("Shares")) {
            FinancialValue(WorkbenchFormat.number(transaction.shares)).monospacedDigit()
          }
        }
        if !transaction.units.isEmpty {
          Divider()
          ForEach(Array(transaction.units.enumerated()), id: \.offset) { _, unit in
            LabeledContent(unit.type == "FEE" ? L10n.text("Fee")
              : unit.type == "TAX" ? L10n.text("Tax")
              : unit.type == "GROSS_VALUE" ? L10n.text("Gross Amount") : unit.type) {
              FinancialValue(WorkbenchFormat.money(unit.amount, unit.currency))
            }
            if let amount = unit.forexAmount, let currency = unit.forexCurrency {
              LabeledContent(L10n.text("Original amount")) {
                FinancialValue(WorkbenchFormat.money(amount, currency))
              }
            }
          }
        }
        if let note = transaction.note, !note.isEmpty {
          FinancialValue(note).font(.caption).textSelection(.enabled)
        }
        if !linked.isEmpty {
          Divider()
          Text(L10n.text("Linked transactions")).font(.subheadline.weight(.semibold))
          ForEach(linked) { row in
            VStack(alignment: .leading, spacing: 4) {
              Text(labels.owner(row)).fontWeight(.medium)
              Text(bookingLabel(row.type)).font(.caption).foregroundStyle(.secondary)
              FinancialValue(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
            }
          }
        }
        if let edit {
          Divider()
          Button(L10n.text("Edit …")) { edit(transaction) }
        }
      }.padding(WorkbenchStyle.panelInset)
    }.accessibilityIdentifier("transaction-selection-inspector")
  }
}

