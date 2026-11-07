import ImportKit

public struct BourseDirectAdapter: PDFAdapter {
  public static let id = "boursedirect"
  public static let priority = 800
  public static func matches(_ raw: String) -> Bool { isBourseDirectDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBourseDirectPDF(raw, context: context)
  }
}
