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
  package func duplicateImportIds(_ preview: ImportPreview) -> Set<String> {
    Self.duplicateImportIds(preview, in: document)
  }

  private nonisolated static func duplicateImportIds(_ preview: ImportPreview, in document: PortfolioDocument) -> Set<String> {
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
  private struct PreparedChange: Sendable {
    let document: PortfolioDocument
    let description: String
    let status: String
  }

  private func canCommit(_ expected: DocumentStamp) -> Bool {
    guard databaseReady, expected.identity == documentIdentity, expected.revision == revision else {
      error = L10n.text(
        "The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    return true
  }

  private func commit(_ expected: DocumentStamp,
    prepare: (PortfolioDocument) throws -> PreparedChange
  ) -> Bool {
    guard canCommit(expected), let model else { return false }
    do {
      let change = try prepare(document)
      return model.saveDocument(change.document, description: change.description, statusMessage: change.status)
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  private func commitInBackground(_ expected: DocumentStamp,
    prepare: @escaping @Sendable (PortfolioDocument) throws -> PreparedChange
  ) async -> Bool {
    guard canCommit(expected), let model else { return false }
    let input = document
    do {
      let change = try await Task.detached(priority: .userInitiated) { try prepare(input) }.value
      guard !Task.isCancelled, canCommit(expected) else { return false }
      return await model.saveDocumentInBackground(change.document, description: change.description,
        statusMessage: change.status, expected: expected)
    } catch {
      if documentIdentity == expected.identity, !Task.isCancelled { self.error = error.localizedDescription }
      return false
    }
  }

  @discardableResult package func commitSecurityCSV(
    _ preview: SecurityCSVPreview, expectedRevision: Int64, expectedIdentity: UUID
  ) -> Bool {
    commit(DocumentStamp(identity: expectedIdentity, revision: expectedRevision)) {
      try Self.prepareSecurities(preview, in: $0)
    }
  }

  @discardableResult package func commitSecurityCSVInBackground(
    _ preview: SecurityCSVPreview, expected: DocumentStamp
  ) async -> Bool {
    await commitInBackground(expected) { try Self.prepareSecurities(preview, in: $0) }
  }

  private nonisolated static func prepareSecurities(
    _ preview: SecurityCSVPreview, in document: PortfolioDocument
  ) throws -> PreparedChange {
    guard preview.errors.isEmpty else {
      throw LedgerError.invalid(L10n.text("The securities import contains errors. Please correct them before continuing."))
    }
    guard !preview.created.isEmpty || !preview.updates.isEmpty else {
      throw LedgerError.invalid(L10n.text("There are no changes to apply."))
    }
    var updated = document
    var seen = Set(document.securities.map(\.id))
    var changed = Set<String>()
    for item in preview.updates {
      guard item.before.id == item.after.id, changed.insert(item.before.id).inserted,
        let index = updated.securities.firstIndex(where: { $0.id == item.before.id }),
        updated.securities[index] == item.before
      else {
        throw LedgerError.invalid(L10n.text("A security changed since the preview was created or appears more than once."))
      }
      // Master-data CSV only changes notes, prices and supported typed attributes
      // of existing securities; identity, feeds and opaque XML metadata stay intact.
      var permitted = item.before
      permitted.note = item.after.note
      permitted.prices = item.after.prices
      permitted.typedAttributes = item.after.typedAttributes
      guard permitted == item.after else {
        throw LedgerError.invalid(L10n.text("The preview contains an unsupported change to security details."))
      }
      updated.securities[index] = item.after
    }
    for security in preview.created {
      guard !security.id.isEmpty, seen.insert(security.id).inserted else {
        throw LedgerError.invalid(L10n.text("The preview contains an existing or duplicate security ID."))
      }
      updated.securities.append(security)
    }
    // Preserve round-trip safety before writing SQLite, including unknown XML
    // aliases/comments and attribute source paths.
    try validatePortfolioXMLMutation(updated)
    return PreparedChange(
      document: updated,
      description:
        "Wertpapier-CSV: \(preview.created.count) neu, \(preview.updates.count) geändert",
      status: L10n.text(
        "Securities CSV: %@ added, %@ updated", String(preview.created.count),
        String(preview.updates.count)))
  }
  @discardableResult package func commitPositionCSV(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    commit(DocumentStamp(identity: expectedIdentity, revision: expectedRevision)) {
      try Self.preparePositions(preview, includingDuplicates: includingDuplicates, in: $0)
    }
  }

  @discardableResult package func commitPositionCSVInBackground(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String> = [], expected: DocumentStamp
  ) async -> Bool {
    await commitInBackground(expected) {
      try Self.preparePositions(preview, includingDuplicates: includingDuplicates, in: $0)
    }
  }

  private nonisolated static func preparePositions(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String>, in document: PortfolioDocument
  ) throws -> PreparedChange {
    let updated = try applyPositionCSV(preview, to: document, includingDuplicates: includingDuplicates)
    let purchases = (updated.transactions.count - document.transactions.count) / 2
    let description = purchases == 1 ? "Ein Kauf importiert" : "\(purchases) Käufe importiert"
    return PreparedChange(document: updated, description: "Bestandsliste: \(description)",
      status: L10n.text("Holdings: %@", purchases == 1 ? L10n.text("One purchase imported")
        : L10n.text("Purchases imported: %@", String(purchases))))
  }

  @discardableResult package func commitImport(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    commit(DocumentStamp(identity: expectedIdentity, revision: expectedRevision)) {
      try Self.prepareBookings(preview, includingDuplicates: includingDuplicates, in: $0)
    }
  }

  @discardableResult package func commitImportInBackground(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expected: DocumentStamp
  ) async -> Bool {
    await commitInBackground(expected) {
      try Self.prepareBookings(preview, includingDuplicates: includingDuplicates, in: $0)
    }
  }

  private nonisolated static func prepareBookings(
    _ preview: ImportPreview, includingDuplicates: Set<String>, in document: PortfolioDocument
  ) throws -> PreparedChange {
    guard preview.errors.isEmpty else {
      throw LedgerError.invalid(L10n.text("The import contains errors. Please correct them before continuing."))
    }
    let duplicates = duplicateImportIds(preview, in: document)
    let included = preview.linkedBookingIds(including: includingDuplicates)
    let transactions = preview.transactions.filter {
      !duplicates.contains($0.id) || included.contains($0.id)
    }
    guard !transactions.isEmpty else {
      throw LedgerError.invalid(L10n.text("No new transactions selected for import."))
    }
    let securities = Set(transactions.compactMap(\.securityId))
    var updated = document
    updated.securities += preview.securities.filter { securities.contains($0.id) }
    updated.transactions += transactions
    return PreparedChange(document: updated,
      description: "\(preview.source): \(transactions.count) Buchungen importiert",
      status: L10n.text(
        "%@: Transactions imported: %@", preview.source, String(transactions.count))
    )
  }
}
