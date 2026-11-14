import AppContracts
import AppInterface
import DesktopComponents
import Foundation
import PortfolioCore
import PortfolioIO

package struct PDFImportBookingDetail {
  package let transaction: Transaction
  package let counterparts: [Transaction]

  package var trade: Transaction? {
    guard transaction.ownerType == "account", ["BUY", "SELL"].contains(transaction.type),
      counterparts.count == 1,
      let counterpart = counterparts.first, counterpart.ownerType == "portfolio",
      counterpart.type == transaction.type, counterpart.securityId == transaction.securityId
    else { return nil }
    return counterpart
  }

  package static func exchangeRateLabel(_ unit: TransactionUnit) -> String? {
    guard let foreign = unit.forexCurrency, foreign != unit.currency,
      let rate = WorkbenchFormat.decimal(unit.exchangeRate)
    else { return nil }
    let formatted = rate.formatted(
      .number.precision(.fractionLength(0...12)).locale(WorkbenchFormat.locale))
    return "1 \(foreign) = \(formatted) \(unit.currency)"
  }

  package init(transaction: Transaction, counterparts: [Transaction]) {
    self.transaction = transaction
    self.counterparts = counterparts
  }
}

package struct PDFImportReview {
  package let selection: ImportBatchSelection
  package let duplicates: Set<String>
  private(set) package var includedDuplicates: Set<String> = []

  package init(
    _ batch: ImportBatchPreview, including fileIds: Set<String>,
    findDuplicates: (ImportPreview) -> Set<String>
  ) {
    selection = assembleImportBatch(batch, including: fileIds)
    duplicates = findDuplicates(selection.preview)
  }

  package var count: Int {
    selection.preview.transactions.count - duplicates.subtracting(includedDuplicates).count
  }

  package var canImport: Bool { count > 0 && selection.preview.errors.isEmpty }

  package func bookingDetail(for id: String?) -> PDFImportBookingDetail? {
    let rows = selection.preview.transactions
    guard let id, let row = rows.first(where: { $0.id == id }) else { return nil }
    let counterparts =
      row.crossEntryId.map { group in
        rows.filter { $0.crossEntryId == group && $0.id != id }
      } ?? []
    return PDFImportBookingDetail(transaction: row, counterparts: counterparts)
  }

  package func sourceFilenames(for transactionId: String, files: [ImportBatchFile]) -> [String] {
    let fileIds =
      selection.transactionSourceFileIds[transactionId]
      ?? Set([selection.transactionFileIds[transactionId]].compactMap { $0 })
    return files.filter { fileIds.contains($0.id) }.map(\.filename)
  }

  package mutating func setDuplicate(_ id: String, included: Bool) {
    guard duplicates.contains(id) else { return }
    let ids = selection.preview.linkedBookingIds(including: [id]).intersection(duplicates)
    if included { includedDuplicates.formUnion(ids) } else { includedDuplicates.subtract(ids) }
  }
}
