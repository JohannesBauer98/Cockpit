import AppContracts
import Combine
import Foundation
import PortfolioCore
import PortfolioIO

@MainActor package final class ImportStore: ObservableObject {
  package weak var model: (any DocumentEditing)?
  package init() {}
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var document: PortfolioDocument {
    model?.document ?? PortfolioDocument()
  }
  private var documentIdentity: UUID {
    model?.documentIdentity ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var revision: Int64 {
    model?.documentRevision ?? 0
  }
  @discardableResult package func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool {
    model?.saveDocument(updated, description: description, statusMessage: statusMessage) ?? false
  }
  @discardableResult package func updateDocument(
    _ description: String = "Änderung", statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool { model?.updateDocument(description, statusMessage: statusMessage, edit) ?? false }
  package func duplicateImportIds(_ preview: ImportPreview) -> Set<String> {
    func identity(_ t: PortfolioCore.Transaction) -> String {
      let amount =
        Decimal(string: t.amount).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.amount
      let shares =
        Decimal(string: t.shares).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.shares
      let date =
        t.date.count == 10 ? t.date + "T00:00:00" : t.date.count == 16 ? t.date + ":00" : t.date
      return [t.ownerType, t.ownerId, t.type, date, amount, t.currency, shares, t.securityId ?? ""]
        .joined(separator: "\u{001f}")
    }
    var seen = Set(document.transactions.map(identity))
    var duplicates: Set<String> = []
    for transaction in preview.transactions {
      if !seen.insert(identity(transaction)).inserted { duplicates.insert(transaction.id) }
    }
    return duplicates.isEmpty ? [] : preview.linkedBookingIds(including: duplicates)
  }
  @discardableResult package func commitSecurityCSV(
    _ preview: SecurityCSVPreview, expectedRevision: Int64, expectedIdentity: UUID
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text(
        "The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    guard preview.errors.isEmpty else {
      error = L10n.text(
        "The securities import contains errors. Please correct them before continuing.")
      return false
    }
    guard !preview.created.isEmpty || !preview.updates.isEmpty else {
      error = L10n.text("There are no changes to apply.")
      return false
    }
    var updated = document
    var seen = Set(document.securities.map(\.id))
    var changed = Set<String>()
    for item in preview.updates {
      guard item.before.id == item.after.id, changed.insert(item.before.id).inserted,
        let index = updated.securities.firstIndex(where: { $0.id == item.before.id }),
        updated.securities[index] == item.before
      else {
        error = L10n.text(
          "A security changed since the preview was created or appears more than once.")
        return false
      }
      // Master-data CSV only changes notes, prices and supported typed attributes
      // of existing securities; identity, feeds and opaque XML metadata stay intact.
      var permitted = item.before
      permitted.note = item.after.note
      permitted.prices = item.after.prices
      permitted.typedAttributes = item.after.typedAttributes
      guard permitted == item.after else {
        error = L10n.text("The preview contains an unsupported change to security details.")
        return false
      }
      updated.securities[index] = item.after
    }
    for security in preview.created {
      guard !security.id.isEmpty, seen.insert(security.id).inserted else {
        error = L10n.text(
          "The preview contains an existing or duplicate security ID.")
        return false
      }
      updated.securities.append(security)
    }
    do {
      // Preserve round-trip safety before writing SQLite, including unknown XML
      // aliases/comments and attribute source paths.
      try validatePortfolioXMLMutation(updated)
    } catch {
      self.error = error.localizedDescription
      return false
    }
    return saveDocument(
      updated,
      description:
        "Wertpapier-CSV: \(preview.created.count) neu, \(preview.updates.count) geändert",
      statusMessage: L10n.text(
        "Securities CSV: %@ added, %@ updated", String(preview.created.count),
        String(preview.updates.count)))
  }
  @discardableResult package func commitPositionCSV(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text(
        "The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    do {
      let updated = try applyPositionCSV(
        preview, to: document, includingDuplicates: includingDuplicates)
      let purchases = (updated.transactions.count - document.transactions.count) / 2
      let description = purchases == 1 ? "Ein Kauf importiert" : "\(purchases) Käufe importiert"
      return saveDocument(
        updated, description: "Bestandsliste: \(description)",
        statusMessage: L10n.text(
          "Holdings: %@",
          purchases == 1
            ? L10n.text("One purchase imported")
            : L10n.text("Purchases imported: %@", String(purchases))))
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  @discardableResult package func commitImport(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    guard preview.errors.isEmpty else {
      error = L10n.text("The import contains errors. Please correct them before continuing.")
      return false
    }
    guard expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text(
        "The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    let duplicates = duplicateImportIds(preview)
    let included = preview.linkedBookingIds(including: includingDuplicates)
    let transactions = preview.transactions.filter {
      !duplicates.contains($0.id) || included.contains($0.id)
    }
    guard !transactions.isEmpty else {
      error = L10n.text("No new transactions selected for import.")
      return false
    }
    let securities = Set(transactions.compactMap(\.securityId))
    return updateDocument(
      "\(preview.source): \(transactions.count) Buchungen importiert",
      statusMessage: L10n.text(
        "%@: Transactions imported: %@", preview.source, String(transactions.count))
    ) {
      document in
      document.securities += preview.securities.filter { securities.contains($0.id) }
      document.transactions += transactions
    }
  }
}
