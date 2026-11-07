import ImportKit

public struct OldenburgischeLandesbankAdapter: PDFAdapter {
  public static let id = "oldenburgischelandesbank"
  public static let priority = 370
  public static func matches(_ raw: String) -> Bool { isOldenburgischeLandesbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseOldenburgischeLandesbankPDF(raw, context: context)
  }
}
