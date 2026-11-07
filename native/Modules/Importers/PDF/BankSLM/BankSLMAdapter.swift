import ImportKit

public struct BankSLMAdapter: PDFAdapter {
  public static let id = "bankslm"
  public static let priority = 580
  public static func matches(_ raw: String) -> Bool { isBankSLMDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBankSLMPDF(raw, context: context)
  }
}
