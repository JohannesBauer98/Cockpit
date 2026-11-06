// SPDX-License-Identifier: EPL-1.0
// Zuordnung und Beträge nach TargobankPDFExtractor.postProcessing in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

struct TargobankPrimary: Codable, Sendable {
  let transactionID: String
  let isin: String
  let wkn: String
}

struct TargobankTaxAttachment: Codable, Sendable {
  let id: String
  let transactionID: String?
  let primaryType: String
  let isin: String
  let wkn: String
  let date: String
  let shares: String
  let currency: String
  let accountID: String
  let amount: String
  let gross: String
  let note: String

  func identifiesSkipped(_ item: ImportSkippedItem) -> Bool {
    item.reason == "Steuerbeilage ohne Zahlbetrag" && item.isin == isin
      && item.date == date && item.amount == amount && item.shares == shares && item.currency == currency
  }
}

public struct TargobankImportMetadata: Codable, Sendable {
  var primaries: [TargobankPrimary]
  var attachments: [TargobankTaxAttachment]
  public var primaryTransactionIDs: [String] { primaries.map(\.transactionID) }
}

/// Die Vorschau eines Einzelbelegs bleibt unverändert. Abweichende Konten, Währungen und mehrdeutige
/// Zuordnungen sperren die Auswahl, bevor eine Buchung übernommen werden kann.
public func reconcileTargobankImport(_ files: [ImportBatchFile], selection: ImportBatchSelection) -> ImportBatchSelection {
  guard selection.preview.errors.isEmpty else { return selection }
  do {
    return try reconcileTargobankSelection(files, selection: selection).selection
  } catch {
    var failure = selection
    failure.preview.errors.append(error.localizedDescription)
    return failure
  }
}

func reconcileTargobankSingleFile(_ preview: ImportPreview) throws -> ImportPreview {
  let fileID = "targobank-single"
  let file = ImportBatchFile(id: fileID, filename: "", preview: preview)
  var selectionPreview = preview
  selectionPreview.skippedItems = preview.skippedItems?.map { item in
    var tagged = item
    tagged.sourceFileId = fileID
    return tagged
  }
  let sources = Dictionary(uniqueKeysWithValues: preview.transactions.map { ($0.id, fileID) })
  let selection = ImportBatchSelection(preview: selectionPreview, transactionFileIds: sources,
    transactionSourceFileIds: sources.mapValues { [$0] }, selectedFileIds: [fileID])
  let outcome = try reconcileTargobankSelection([file], selection: selection)
  var result = outcome.selection.preview
  result.targobank?.attachments.removeAll { outcome.mergedTaxIDs.contains($0.id) }
  result.skippedItems = result.skippedItems?.map { item in
    var untagged = item
    untagged.sourceFileId = nil
    return untagged
  }
  if result.targobank?.attachments.isEmpty == true && !outcome.mergedTaxIDs.isEmpty {
    result.warnings.removeAll { $0 == targoAttachmentNotice || $0 == targoUnmatchedTaxNotice }
  }
  // Bereits zusammengeführte Buchungen sind bei späterer Dateiauswahl keine erneuten Kandidaten.
  result.targobank?.primaries.removeAll {
    outcome.mergedPrimaryIDs.contains($0.transactionID)
  }
  if result.targobank?.primaries.isEmpty == true && result.targobank?.attachments.isEmpty == true {
    result.targobank = nil
  }
  return result
}

private struct TargobankReconciliation {
  var selection: ImportBatchSelection
  var mergedTaxIDs: Set<String> = []
  var mergedPrimaryIDs: Set<String> = []
}

private func reconcileTargobankSelection(_ files: [ImportBatchFile], selection: ImportBatchSelection) throws
  -> TargobankReconciliation {
  var outcome = TargobankReconciliation(selection: selection)
  let selected = files.filter {
    selection.selectedFileIds.contains($0.id) && $0.preview.source == targobankSource && $0.preview.errors.isEmpty
  }
  let primaries = selected.flatMap { file in
    (file.preview.targobank?.primaries ?? []).map { (file, $0) }
  }
  let taxes = selected.flatMap { file in
    (file.preview.targobank?.attachments ?? []).map { (file, $0) }
  }
  guard !primaries.isEmpty && !taxes.isEmpty else { return outcome }

  var removed: Set<String> = []
  var mergedFiles: Set<String> = []
  let transactionIndices = Dictionary(uniqueKeysWithValues: selection.preview.transactions.indices.map {
    (selection.preview.transactions[$0].id, $0)
  })
  let matches = try primaries.map { file, primary in
    guard let index = transactionIndices[primary.transactionID],
          selection.transactionFileIds[primary.transactionID] == file.id else {
      throw targoError("Hauptabrechnung fehlt in der Dateiauswahl.")
    }
    return (file, primary, index)
  }
  for (taxFile, tax) in taxes {
    let taxIndex = try tax.transactionID.map { taxID in
      guard let index = transactionIndices[taxID], selection.transactionFileIds[taxID] == taxFile.id else {
        throw targoError("Steuerbuchung fehlt in der Dateiauswahl.")
      }
      let posting = selection.preview.transactions[index]
      guard posting.type == "TAXES", posting.ownerId == tax.accountID, posting.currency == tax.currency,
            posting.date == tax.date, posting.amount == tax.amount, posting.units.isEmpty else {
        throw targoError("Steuerbuchung stimmt nicht mit der Steuerbeilage überein.")
      }
      return index
    }
    let securityIDs = Set(matches.compactMap { _, primary, index in
      primary.isin == tax.isin && primary.wkn == tax.wkn
        ? selection.preview.transactions[index].securityId : nil
    })
    guard securityIDs.count <= 1 else {
      throw targoError("Mehrere Wertpapier-Stammdatensätze passen zur ausgewählten Steuerbeilage.")
    }
    let candidates = matches.filter { _, primary, index in
      let transaction = selection.preview.transactions[index]
      return primary.isin == tax.isin && transaction.type == tax.primaryType
        && transaction.date.prefix(10) == tax.date.prefix(10)
    }
    guard !candidates.isEmpty else {
      // Ohne Datumszuordnung bleibt die Steuerbuchung eigenständig, verwendet aber denselben Stammdatensatz.
      if let securityID = securityIDs.first, let index = taxIndex,
         selection.preview.transactions[index].securityId != securityID {
        let currentID = selection.preview.transactions[index].securityId
        guard taxFile.preview.securities.contains(where: { $0.id == currentID && $0.isin == tax.isin && $0.wkn == tax.wkn }) else {
          throw targoError("Steuerbeilage und Abrechnung verweisen auf verschiedene vorhandene Wertpapiere.")
        }
        outcome.selection.preview.transactions[index].securityId = securityID
      }
      continue
    }
    guard candidates.count == 1, let (primaryFile, primary, index) = candidates.first,
          !outcome.mergedPrimaryIDs.contains(primary.transactionID) else {
      throw targoError("Mehrere Abrechnungen oder Steuerbeilagen für dasselbe Wertpapier am selben Tag.")
    }
    var transaction = outcome.selection.preview.transactions[index]
    guard primary.wkn == tax.wkn && decimalValue(transaction.shares) == decimalValue(tax.shares) else {
      throw targoError("Wertpapierkennungen oder Stückzahlen von Abrechnung und Steuerbeilage weichen ab.")
    }
    let counter: Int?
    if let cross = transaction.crossEntryId {
      let counterpart = selection.preview.transactions.indices.filter {
        selection.preview.transactions[$0].crossEntryId == cross
          && selection.preview.transactions[$0].ownerType == "account"
      }
      guard counterpart.count == 1 else { throw targoError("Gegenbuchung des Wertpapierhandels fehlt.") }
      counter = counterpart[0]
    } else { counter = nil }
    let cash = counter.map { selection.preview.transactions[$0] } ?? transaction
    guard cash.ownerType == "account", !cash.ownerId.isEmpty, cash.ownerId == tax.accountID,
          cash.currency == tax.currency, transaction.currency == tax.currency else {
      throw targoError("Steuerbeilage und Abrechnung gehören nicht zum selben Verrechnungskonto und zur selben Währung.")
    }
    if let taxIndex {
      removed.insert(selection.preview.transactions[taxIndex].id)
    } else {
      guard decimalValue(tax.amount) == 0 else { throw targoError("Steuerbeilage mit Zahlbetrag ist unvollständig.") }
      outcome.selection.preview.skippedItems?.removeAll {
        $0.sourceFileId == taxFile.id && tax.identifiesSkipped($0)
      }
    }
    try applyTargobankTax(tax, to: &transaction)
    outcome.selection.preview.transactions[index] = transaction
    let sources: Set<String> = [primaryFile.id, taxFile.id]
    outcome.selection.transactionSourceFileIds[transaction.id] = sources
    if let counter {
      outcome.selection.preview.transactions[counter].amount = transaction.amount
      outcome.selection.preview.transactions[counter].note = transaction.note
      outcome.selection.transactionSourceFileIds[cash.id] = sources
    }
    outcome.mergedTaxIDs.insert(tax.id)
    outcome.mergedPrimaryIDs.insert(primary.transactionID)
    mergedFiles.formUnion(sources)
  }
  outcome.selection.preview.transactions.removeAll { removed.contains($0.id) }
  for id in removed {
    outcome.selection.transactionFileIds.removeValue(forKey: id)
    outcome.selection.transactionSourceFileIds.removeValue(forKey: id)
  }
  let referenced = Set(outcome.selection.preview.transactions.compactMap(\.securityId))
  outcome.selection.preview.securities.removeAll { !referenced.contains($0.id) }
  guard !outcome.mergedTaxIDs.isEmpty else { return outcome }
  let retainNames = Set(selected.filter { !mergedFiles.contains($0.id) }.map(\.filename))
  let obsolete = Set<String>(selected.filter { mergedFiles.contains($0.id) && !retainNames.contains($0.filename) }
    .flatMap { file in
      [targoAttachmentNotice, targoUnmatchedTaxNotice].compactMap { notice in
        let metadata = file.preview.targobank
        let pending = notice == targoAttachmentNotice
          ? metadata?.primaries.contains { !outcome.mergedPrimaryIDs.contains($0.transactionID) }
          : metadata?.attachments.contains { !outcome.mergedTaxIDs.contains($0.id) }
        guard pending != true else { return nil }
        return file.filename.isEmpty ? notice : "\(file.filename): \(notice)"
      }
    })
  outcome.selection.preview.warnings.removeAll { obsolete.contains($0) }
  outcome.selection.preview.warnings.append(
    "Targobank: \(outcome.mergedTaxIDs.count) Abrechnung(en) mit der zugehörigen Steuerbeilage zusammengeführt.")
  return outcome
}

private func applyTargobankTax(_ tax: TargobankTaxAttachment, to transaction: inout Transaction) throws {
  let taxAmount = decimalValue(try importNumber(tax.amount, locale: "en", precision: 2))
  guard taxAmount >= 0 else { throw targoError("Negativer Steuerbetrag.") }
  var amount = decimalValue(transaction.amount)
  if transaction.type == "DIVIDENDS" {
    let taxGross = decimalValue(try importNumber(tax.gross, locale: "en", precision: 2))
    let withheld = transaction.units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let originalGross = amount + withheld
    if taxAmount == 0 && taxGross < originalGross {
      transaction.units.append(TransactionUnit(type: "TAX", amount: decimalString(originalGross - taxGross),
        currency: transaction.currency))
    }
    amount = taxGross - withheld
  }
  amount += transaction.type == "BUY" ? taxAmount : -taxAmount
  guard amount >= 0 else { throw targoError("Steuern überschreiten den Betrag der Abrechnung.") }
  transaction.amount = decimalString(amount)
  transaction.units.append(TransactionUnit(type: "TAX", amount: tax.amount, currency: transaction.currency))
  if let index = transaction.units.firstIndex(where: { $0.type == "GROSS_VALUE" }) {
    let unit = transaction.units[index]
    let costs = transaction.units.filter { $0.type == "TAX" || $0.type == "FEE" }
      .reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let gross = amount + (transaction.type == "BUY" ? -costs : costs)
    if gross != decimalValue(unit.amount) {
      guard let foreign = unit.forexAmount, let code = unit.forexCurrency, let rate = unit.exchangeRate else {
        throw targoError("Abrechnung enthält unvollständige Bruttoeinheit.")
      }
      let corrected = try buildGrossValueUnit(transaction: transaction, forexAmount: foreign,
                                               forexCurrency: code, exchangeRate: rate)
      transaction.units.remove(at: index)
      transaction.units.append(corrected)
    }
  }
  transaction.note = [transaction.note, tax.note].compactMap { $0 }.joined(separator: " | ")
}
