import ImportKit

public struct AustrianAnadiBankAdapter: PDFAdapter {
  public static let id = "austriananadibank"
  public static let priority = 230
  public static func matches(_ raw: String) -> Bool { isAustrianAnadiBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAustrianAnadiBankPDF(raw, context: context)
  }
}
