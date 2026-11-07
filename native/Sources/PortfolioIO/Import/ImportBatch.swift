// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// A PDF's extracted text, or a per-file reading failure. File IDs remain stable while the
/// user changes the selection; filenames are display labels and need not be unique.
public struct PDFImportInput: Identifiable, Sendable {
  public var id: String
  public var filename: String
  public var text: String?
  public var error: String?

  public init(
    id: String = UUID().uuidString, filename: String, text: String? = nil, error: String? = nil
  ) {
    self.id = id
    self.filename = filename
    self.text = text
    self.error = error
  }
}

public struct ImportBatchFile: Identifiable, Codable, Sendable {
  public var id: String
  public var filename: String
  public var preview: ImportPreview

  public init(id: String, filename: String, preview: ImportPreview) {
    self.id = id
    self.filename = filename
    self.preview = preview
  }
}

public struct ImportBatchPreview: Codable, Sendable {
  public var files: [ImportBatchFile]
  /// Includes new securities from every successful file. A selected file may reference a
  /// security first introduced by another, subsequently excluded file.
  public var securities: [Security]
  public var existingSecurityIds: Set<String>

  public init(files: [ImportBatchFile], securities: [Security], existingSecurityIds: Set<String>) {
    self.files = files
    self.securities = securities
    self.existingSecurityIds = existingSecurityIds
  }
}

public struct ImportBatchSelection: Sendable {
  public var preview: ImportPreview
  public var transactionFileIds: [String: String]
  public var transactionSourceFileIds: [String: Set<String>]
  public var selectedFileIds: Set<String>
}

/// Files are parsed in selection order against a shared security cache. Failed previews
/// never seed that cache. The caller must propagate cancellation to the parsing task.
public func parsePDFBatch(_ files: [PDFImportInput], context: ImportContext) -> ImportBatchPreview {
  var shared = context
  var output: [ImportBatchFile] = []
  var securities: [Security] = []
  var knownIds = Set(context.existingSecurities.map(\.id))
  for file in files {
    var preview: ImportPreview
    if Task.isCancelled {
      preview = ImportPreview(source: "PDF")
      preview.errors = ["Einlesen abgebrochen."]
    } else if let error = file.error {
      preview = ImportPreview(source: "PDF")
      preview.errors = [error]
    } else if let text = file.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      preview = parsePDFText(text, context: shared)
    } else {
      preview = ImportPreview(source: "PDF")
      preview.errors = ["Die PDF-Datei enthält keinen lesbaren Text."]
    }
    if preview.errors.isEmpty {
      for security in preview.securities {
        guard knownIds.insert(security.id).inserted else { continue }
        // A tax-only supplement carries only the account currency. During reconciliation,
        // use the main statement as the authority for security metadata.
        if preview.targobank?.primaryTransactionIDs.isEmpty != true {
          shared.existingSecurities.append(security)
        }
        securities.append(security)
      }
    }
    output.append(ImportBatchFile(id: file.id, filename: file.filename, preview: preview))
  }
  return ImportBatchPreview(
    files: output, securities: securities,
    existingSecurityIds: Set(context.existingSecurities.map(\.id)))
}

/// Select whole documents, preserving linked account/portfolio entries. Invalid selected
/// documents block the whole commit; excluding them is an explicit user decision.
/// Bank-specific reconciliation uses only the selected documents.
public func assembleImportBatch(_ batch: ImportBatchPreview, including fileIds: Set<String>)
  -> ImportBatchSelection
{
  var result = ImportPreview(
    source: "PDF-Import (\(fileIds.count) \(fileIds.count == 1 ? "Datei" : "Dateien"))")
  var sources: [String: String] = [:]
  var fileIndex: [String: ImportBatchFile] = [:]
  var securityIndex: [String: Security] = [:]
  var crossEntrySources: [String: String] = [:]
  for file in batch.files {
    if fileIndex.updateValue(file, forKey: file.id) != nil {
      result.errors.append(
        "Die Dateiliste enthält eine doppelte interne Kennung. Bitte erneut einlesen.")
    }
  }
  if !fileIds.isSubset(of: Set(fileIndex.keys)) {
    result.errors.append(
      "Eine ausgewählte Datei gehört nicht mehr zur Vorschau. Bitte erneut einlesen.")
  }
  for security in batch.securities {
    if batch.existingSecurityIds.contains(security.id) {
      result.errors.append(
        "Eine neue Wertpapierkennung ist bereits im Portfolio vorhanden. Bitte erneut einlesen.")
    }
    if let existing = securityIndex[security.id], existing != security {
      result.errors.append(
        "Widersprüchliche Wertpapierdaten im Dateiimport. Bitte erneut einlesen.")
    } else {
      securityIndex[security.id] = security
    }
  }
  var visitedFiles = Set<String>()
  for file in batch.files where fileIds.contains(file.id) && visitedFiles.insert(file.id).inserted {
    result.warnings += file.preview.warnings.map { "\(file.filename): \($0)" }
    result.errors += file.preview.errors.map { "\(file.filename): \($0)" }
    guard file.preview.errors.isEmpty else { continue }
    if let groups = file.preview.atomicBookingGroups {
      let ids = Set(file.preview.transactions.map(\.id))
      if groups.allSatisfy({ $0.count >= 2 && Set($0).count == $0.count && ids.isSuperset(of: $0) }) {
        result.atomicBookingGroups = (result.atomicBookingGroups ?? []) + groups
      } else {
        result.errors.append("\(file.filename): related bookings are missing from the preview.")
      }
    }
    for var skipped in file.preview.skippedItems ?? [] {
      skipped.sourceFileId = file.id; skipped.sourceFilename = file.filename
      if result.skippedItems == nil { result.skippedItems = [] }
      result.skippedItems?.append(skipped)
    }
    for transaction in file.preview.transactions {
      if sources[transaction.id] != nil {
        result.errors.append("\(file.filename): Doppelte Buchungskennung; bitte erneut einlesen.")
        continue
      }
      if let cross = transaction.crossEntryId {
        if let otherFile = crossEntrySources[cross], otherFile != file.id {
          result.errors.append(
            "\(file.filename): Eine Buchungsverknüpfung verbindet mehrere Dateien; bitte erneut einlesen."
          )
        } else {
          crossEntrySources[cross] = file.id
        }
      }
      if let security = transaction.securityId,
        !batch.existingSecurityIds.contains(security), securityIndex[security] == nil
      {
        result.errors.append(
          "\(file.filename): Wertpapierdaten einer Buchung fehlen; bitte erneut einlesen.")
      }
      sources[transaction.id] = file.id
      result.transactions.append(transaction)
    }
  }
  let referenced = Set(result.transactions.compactMap(\.securityId))
  var includedSecurities = Set<String>()
  result.securities = batch.securities.filter {
    referenced.contains($0.id) && !batch.existingSecurityIds.contains($0.id)
      && includedSecurities.insert($0.id).inserted
  }
  let selection = ImportBatchSelection(
    preview: result, transactionFileIds: sources,
    transactionSourceFileIds: sources.mapValues { [$0] }, selectedFileIds: fileIds)
  let commerzbank = reconcileCommerzbankImport(batch.files, selection: selection)
  let comdirect = reconcileComdirectImport(batch.files, selection: commerzbank)
  let targobank = reconcileTargobankImport(batch.files, selection: comdirect)
  return reconcileArkeaDirectBankImport(batch.files, selection: targobank)
}
