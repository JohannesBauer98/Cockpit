import ImportKit

public struct UmweltBankAdapter: PDFAdapter {
  public static let id = "umweltbank"
  public static let priority = 810
  public static func matches(_ raw: String) -> Bool { isUmweltBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseUmweltBankPDF(raw, context: context)
  }
}
