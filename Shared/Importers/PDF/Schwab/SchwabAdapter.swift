import ImportKit

public struct SchwabAdapter: PDFAdapter {
  public static let id = "schwab"
  public static let priority = 220
  public static func matches(_ raw: String) -> Bool { isSchwabDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSchwabPDF(raw, context: context)
  }
}
