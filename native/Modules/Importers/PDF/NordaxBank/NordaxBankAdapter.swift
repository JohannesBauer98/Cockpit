import ImportKit

public struct NordaxBankAdapter: PDFAdapter {
  public static let id = "nordaxbank"
  public static let priority = 80
  public static func matches(_ raw: String) -> Bool { isNordaxBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseNordaxBankPDF(raw, context: context)
  }
}
