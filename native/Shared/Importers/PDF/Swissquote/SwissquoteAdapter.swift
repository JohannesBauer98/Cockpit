import ImportKit

public struct SwissquoteAdapter: PDFAdapter {
  public static let id = "swissquote"
  public static let priority = 620
  public static func matches(_ raw: String) -> Bool { isSwissquoteDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSwissquotePDF(raw, context: context)
  }
}
