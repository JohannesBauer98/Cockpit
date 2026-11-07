import ImportKit

public struct NIBCBankAdapter: PDFAdapter {
  public static let id = "nibcbank"
  public static let priority = 140
  public static func matches(_ raw: String) -> Bool { isNIBCBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseNIBCBankPDF(raw, context: context)
  }
}
