import ImportKit

public struct BoursoBankAdapter: PDFAdapter {
  public static let id = "boursobank"
  public static let priority = 830
  public static func matches(_ raw: String) -> Bool { isBoursoBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBoursoBankPDF(raw, context: context)
  }
}
