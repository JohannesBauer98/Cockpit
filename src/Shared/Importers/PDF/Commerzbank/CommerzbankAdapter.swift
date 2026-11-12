import ImportKit

public struct CommerzbankAdapter: PDFAdapter {
  public static let id = "commerzbank"
  public static let priority = 1130
  public static func matches(_ raw: String) -> Bool { isCommerzbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseCommerzbankPDF(raw, context: context)
  }
}
