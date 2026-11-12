import ImportKit
import PDFAdapters

public func parsePDFText(_ raw: String, context: ImportContext) -> ImportPreview {
  PDFAdapterRegistry.parse(raw, context: context)
}
