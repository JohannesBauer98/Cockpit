import ImportKit

public struct OpenBankAdapter: PDFAdapter {
  public static let id = "openbank"
  public static let priority = 1070
  public static func matches(_ raw: String) -> Bool { isOpenBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseOpenBankPDF(raw, context: context)
  }
}
