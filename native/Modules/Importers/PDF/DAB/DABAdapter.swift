import ImportKit

public struct DABAdapter: PDFAdapter {
  public static let id = "dab"
  public static let priority = 1000
  public static func matches(_ raw: String) -> Bool { isDABDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDABPDF(raw, context: context)
  }
}
