import ImportKit

public struct RaisinBankAdapter: PDFAdapter {
  public static let id = "raisinbank"
  public static let priority = 1050
  public static func matches(_ raw: String) -> Bool { isRaisinBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRaisinBankPDF(raw, context: context)
  }
}
