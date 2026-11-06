import Foundation
import PDFKit
import PortfolioIO

enum PDFImportLoader {
  static let maxFiles = 40
  private static let maxFileBytes = 64 * 1_024 * 1_024
  private static let maxBatchBytes = 256 * 1_024 * 1_024
  private static let maxPages = 1_000
  private static let maxFileTextBytes = 8 * 1_024 * 1_024
  private static let maxBatchTextBytes = 32 * 1_024 * 1_024

  static func load(_ urls: [URL], context: ImportContext) throws -> ImportBatchPreview {
    guard (1...maxFiles).contains(urls.count) else {
      throw ViewInputError(L10n.text("Wähle zwischen 1 und %@ PDF-Dateien pro Import.", String(maxFiles)))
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

  static func loadText(_ url: URL) throws -> String {
    var remainingBytes = maxBatchBytes
    return try extract(url, remainingBytes: &remainingBytes, remainingTextBytes: maxBatchTextBytes)
  }

  private static func extract(
    _ url: URL, remainingBytes: inout Int, remainingTextBytes: Int
  ) throws -> String {
    let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard resource.isRegularFile == true, let size = resource.fileSize else {
      throw ViewInputError(L10n.text("Die ausgewählte Datei lässt sich nicht lesen."))
    }
    guard size <= maxFileBytes else {
      throw ViewInputError(L10n.text("Die PDF-Datei überschreitet 64 MB."))
    }
    guard size <= remainingBytes else {
      throw ViewInputError(L10n.text("Die ausgewählten PDF-Dateien überschreiten zusammen 256 MB."))
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let limit = min(maxFileBytes, remainingBytes)
    guard let data = try handle.read(upToCount: limit + 1) else {
      throw ViewInputError(L10n.text("Die PDF-Datei ist leer."))
    }
    guard data.count <= limit else {
      throw ViewInputError(L10n.text("Die PDF-Datei wurde vergrößert und überschreitet das Leselimit."))
    }
    remainingBytes -= data.count
    try Task.checkCancellation()
    guard let pdf = PDFDocument(data: data), !pdf.isLocked else {
      throw ViewInputError(L10n.text("Die PDF-Datei ist beschädigt oder passwortgeschützt."))
    }
    guard pdf.pageCount <= maxPages else {
      throw ViewInputError(L10n.text("Die PDF-Datei enthält mehr als %@ Seiten.", String(maxPages)))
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
          throw ViewInputError(L10n.text("Die ausgelesene Textmenge überschreitet das Importlimit."))
        }
        text += separator
        text += page
      }
    }
    guard !WorkbenchFormat.trimmed(text).isEmpty else {
      throw ViewInputError(L10n.text("Die PDF-Datei enthält keinen lesbaren Text."))
    }
    return text
  }
}
