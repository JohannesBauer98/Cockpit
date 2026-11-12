import ImportKit

public struct UBSBankAdapter: PDFAdapter {
  public static let id = "ubsbank"
  public static let priority = 540
  public static func matches(_ raw: String) -> Bool { isUBSBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseUBSBankPDF(raw, context: context)
  }
}
