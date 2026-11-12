import ImportKit

public struct ThurgauerKantonalbankAdapter: PDFAdapter {
  public static let id = "thurgauerkantonalbank"
  public static let priority = 210
  public static func matches(_ raw: String) -> Bool { isThurgauerKantonalbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseThurgauerKantonalbankPDF(raw, context: context)
  }
}
