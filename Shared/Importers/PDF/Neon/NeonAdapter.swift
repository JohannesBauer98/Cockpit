import ImportKit

public struct NeonAdapter: PDFAdapter {
  public static let id = "neon"
  public static let priority = 520
  public static func matches(_ raw: String) -> Bool { isNeonDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseNeonPDF(raw, context: context)
  }
}
