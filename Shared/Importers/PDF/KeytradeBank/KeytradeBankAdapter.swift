import ImportKit

public struct KeytradeBankAdapter: PDFAdapter {
  public static let id = "keytradebank"
  public static let priority = 500
  public static func matches(_ raw: String) -> Bool { isKeytradeBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseKeytradeBankPDF(raw, context: context)
  }
}
