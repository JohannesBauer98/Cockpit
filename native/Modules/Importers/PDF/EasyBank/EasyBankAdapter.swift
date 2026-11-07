import ImportKit

public struct EasyBankAdapter: PDFAdapter {
  public static let id = "easybank"
  public static let priority = 10
  public static func matches(_ raw: String) -> Bool { isEasyBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseEasyBankPDF(raw, context: context)
  }
}
