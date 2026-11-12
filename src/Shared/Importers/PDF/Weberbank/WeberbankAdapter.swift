import ImportKit

public struct WeberbankAdapter: PDFAdapter {
  public static let id = "weberbank"
  public static let priority = 900
  public static func matches(_ raw: String) -> Bool { isWeberbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseWeberbankPDF(raw, context: context)
  }
}
