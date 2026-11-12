import ImportKit

public struct UnicreditAdapter: PDFAdapter {
  public static let id = "unicredit"
  public static let priority = 380
  public static func matches(_ raw: String) -> Bool { isUnicreditDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseUnicreditPDF(raw, context: context)
  }
}
