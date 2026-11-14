import AppContracts
import AppPresentation
import AppSession
import Foundation
import PortfolioCore
import PortfolioIO

package struct PDFImportRequest: Identifiable, Sendable {
  package let id = UUID()
  package let urls: [URL]
  package let context: ImportContext
  package let document: DocumentStamp

  package init(urls: [URL], context: ImportContext, document: DocumentStamp) {
    self.urls = urls
    self.context = context
    self.document = document
  }
}

package func checkBookingImportSize(_ url: URL) throws {
  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
  guard size <= 64 * 1024 * 1024 else { throw ViewInputError(L10n.text("The file is too large.")) }
}

package func readBookingImportText(_ url: URL) throws -> String {
  try checkBookingImportSize(url)
  return try String(contentsOf: url, encoding: .utf8)
}

package func loadBookingImport(
  url: URL, context: ImportContext, format: ImportKind, mapping: CSVMapping?,
  flexDestinations: [String: IBFlexStatementDestination]
) throws -> ImportPreview {
  try checkBookingImportSize(url)
  if format == .xtb {
    return parseXTBCSV(try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  if format == .tradeRepublic {
    return parseTradeRepublicCSV(
      try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  let text = try String(contentsOf: url, encoding: .utf8)
  if let mapping { return parseCSV(text, context: context, mapping: mapping) }
  return parseIBFlexXML(text, context: context, statementDestinations: flexDestinations)
}
