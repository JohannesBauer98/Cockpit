import AppContracts
import Foundation
import PDFKit
import PortfolioCore
import PortfolioIO

package enum PDFImportLoader {
  package static let maxFiles = 40
  private static let maxFileBytes = 64 * 1_024 * 1_024
  private static let maxBatchBytes = 256 * 1_024 * 1_024
  private static let maxPages = 1_000
  private static let maxFileTextBytes = 8 * 1_024 * 1_024
  private static let maxBatchTextBytes = 32 * 1_024 * 1_024

  package static func load(_ urls: [URL], context: ImportContext) throws -> ImportBatchPreview {
    guard (1...maxFiles).contains(urls.count) else {
      throw LedgerError.invalid(
        L10n.text("Choose between 1 and %@ PDF files per import.", String(maxFiles)))
    }
    var inputs: [PDFImportInput] = []
    var remainingBytes = maxBatchBytes
    var remainingTextBytes = maxBatchTextBytes
    for url in urls {
      try Task.checkCancellation()
      let filename = url.lastPathComponent
      do {
        let text = try autoreleasepool {
          try extract(url, remainingBytes: &remainingBytes, remainingTextBytes: remainingTextBytes)
        }
        remainingTextBytes -= text.utf8.count
        inputs.append(PDFImportInput(filename: filename, text: text))
      } catch {
        try Task.checkCancellation()
        inputs.append(PDFImportInput(filename: filename, error: error.localizedDescription))
      }
    }
    try Task.checkCancellation()
    return parsePDFBatch(inputs, context: context)
  }

  package static func loadText(_ url: URL) throws -> String {
    var remainingBytes = maxBatchBytes
    return try extract(url, remainingBytes: &remainingBytes, remainingTextBytes: maxBatchTextBytes)
  }

  private static func extract(
    _ url: URL, remainingBytes: inout Int, remainingTextBytes: Int
  ) throws -> String {
    let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard resource.isRegularFile == true, let size = resource.fileSize else {
      throw LedgerError.invalid(L10n.text("The selected file could not be read."))
    }
    guard size <= maxFileBytes else {
      throw LedgerError.invalid(L10n.text("The PDF exceeds 64 MB."))
    }
    guard size <= remainingBytes else {
      throw LedgerError.invalid(L10n.text("The selected PDF files exceed 256 MB in total."))
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let limit = min(maxFileBytes, remainingBytes)
    guard let data = try handle.read(upToCount: limit + 1) else {
      throw LedgerError.invalid(L10n.text("The PDF is empty."))
    }
    guard data.count <= limit else {
      throw LedgerError.invalid(L10n.text("The PDF grew beyond the read limit."))
    }
    remainingBytes -= data.count
    try Task.checkCancellation()
    guard let pdf = PDFDocument(data: data), !pdf.isLocked else {
      throw LedgerError.invalid(L10n.text("The PDF is damaged or password-protected."))
    }
    guard pdf.pageCount <= maxPages else {
      throw LedgerError.invalid(L10n.text("The PDF contains more than %@ pages.", String(maxPages)))
    }

    let textLimit = min(maxFileTextBytes, remainingTextBytes)
    var textBytes = 0
    var text = ""
    for index in 0..<pdf.pageCount {
      try Task.checkCancellation()
      try autoreleasepool {
        guard let page = pdf.page(at: index)?.string, !page.isEmpty else { return }
        let separator = text.isEmpty ? "" : "\n"
        textBytes += page.utf8.count + separator.utf8.count
        guard textBytes <= textLimit else {
          throw LedgerError.invalid(L10n.text("The extracted text exceeds the import limit."))
        }
        text += separator
        text += page
      }
    }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw LedgerError.invalid(L10n.text("The PDF contains no readable text."))
    }
    return text
  }
}
