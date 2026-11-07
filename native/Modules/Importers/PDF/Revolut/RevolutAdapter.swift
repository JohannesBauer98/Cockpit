import ImportKit

public struct RevolutAdapter: PDFAdapter {
  public static let id = "revolut"
  public static let priority = 730
  public static func matches(_ raw: String) -> Bool { isRevolutDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRevolutPDF(raw, context: context)
  }
}
