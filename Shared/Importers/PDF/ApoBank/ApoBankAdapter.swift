import ImportKit

public struct ApoBankAdapter: PDFAdapter {
  public static let id = "apobank"
  public static let priority = 740
  public static func matches(_ raw: String) -> Bool { isApoBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseApoBankPDF(raw, context: context)
  }
}
