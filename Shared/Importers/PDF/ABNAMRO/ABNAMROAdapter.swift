import ImportKit

public struct ABNAMROAdapter: PDFAdapter {
  public static let id = "abnamro"
  public static let priority = 290
  public static func matches(_ raw: String) -> Bool { isABNAMRODocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseABNAMROPDF(raw, context: context)
  }
}
