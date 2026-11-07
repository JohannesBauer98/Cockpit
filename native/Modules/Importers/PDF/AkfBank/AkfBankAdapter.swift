import ImportKit

public struct AkfBankAdapter: PDFAdapter {
  public static let id = "akfbank"
  public static let priority = 280
  public static func matches(_ raw: String) -> Bool { isAkfBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAkfBankPDF(raw, context: context)
  }
}
