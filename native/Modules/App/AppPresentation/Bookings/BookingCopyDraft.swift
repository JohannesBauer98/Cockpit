import AppContracts
import Foundation
import PortfolioCore

package struct BookingCopyDraft: Identifiable {
  package static let types = [
    "DEPOSIT", "REMOVAL", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
    "TAX_REFUND",
  ]

  package let id = UUID()
  package let source: Transaction
  package let stamp: DocumentStamp

  package init?(sourceId: String, document: PortfolioDocument, stamp: DocumentStamp) {
    guard let source = document.transactions.first(where: { $0.id == sourceId }),
      Self.supports(source, in: document)
    else { return nil }
    self.source = source
    self.stamp = stamp
  }

  package static func supports(_ row: Transaction, in document: PortfolioDocument) -> Bool {
    row.ownerType == "account" && types.contains(row.type)
      && row.crossEntryId == nil && row.units.isEmpty && row.securityId == nil && row.exDate == nil
      && WorkbenchFormat.decimal(row.shares) == 0
      && document.accounts.contains { $0.id == row.ownerId && $0.currency == row.currency }
      && !document.plans.contains { $0.transactionIds.contains(row.id) }
  }

  package func transaction(
    ownerId: String, type: String, date: Date, time: String, amount: String, note: String,
    in document: PortfolioDocument, stamp: DocumentStamp
  ) throws -> Transaction {
    guard self.stamp == stamp, document.transactions.contains(source),
      Self.supports(source, in: document)
    else { throw ViewInputError(L10n.text("The transaction has changed. Open a new draft.")) }
    guard Self.types.contains(type),
      let account = document.accounts.first(where: {
        $0.id == ownerId && $0.currency == source.currency
      })
    else {
      throw ViewInputError(
        L10n.text("Select an account in the original currency and a basic transaction type."))
    }
    let enteredAmount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Amount"))
    let unchanged = WorkbenchFormat.decimal(enteredAmount) == WorkbenchFormat.decimal(source.amount)
    let timestamp = try WorkbenchFormat.transactionDate(date, time: time, preserving: source.date)
    let trimmed = WorkbenchFormat.trimmed(note)
    let note = note == (source.note ?? "") ? source.note : trimmed.isEmpty ? nil : trimmed
    return Transaction(
      id: UUID().uuidString, ownerType: "account", ownerId: ownerId, type: type, date: timestamp,
      amount: unchanged ? source.amount : enteredAmount, currency: account.currency,
      shares: source.shares, note: note)
  }
}
