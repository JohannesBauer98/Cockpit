import ImportKit

public struct TargobankAdapter: PDFAdapter {
  public static let id = "targobank"
  public static let priority = 630
  public static func matches(_ raw: String) -> Bool { isTargobankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseTargobankPDF(raw, context: context)
  }
}
