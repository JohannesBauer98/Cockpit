import ImportKit

public struct AvivaAdapter: PDFAdapter {
  public static let id = "aviva"
  public static let priority = 190
  public static func matches(_ raw: String) -> Bool { isAvivaDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAvivaPDF(raw, context: context)
  }
}
