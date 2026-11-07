import ImportKit

public struct BawagAdapter: PDFAdapter {
  public static let id = "bawag"
  public static let priority = 30
  public static func matches(_ raw: String) -> Bool { isBawagDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBawagPDF(raw, context: context)
  }
}
