import ImportKit

public struct DekaBankAdapter: PDFAdapter {
  public static let id = "dekabank"
  public static let priority = 330
  public static func matches(_ raw: String) -> Bool { isDekaBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDekaBankPDF(raw, context: context)
  }
}
