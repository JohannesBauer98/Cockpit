import ImportKit

public struct RelaiAdapter: PDFAdapter {
  public static let id = "relai"
  public static let priority = 50
  public static func matches(_ raw: String) -> Bool { isRelaiDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRelaiPDF(raw, context: context)
  }
}
