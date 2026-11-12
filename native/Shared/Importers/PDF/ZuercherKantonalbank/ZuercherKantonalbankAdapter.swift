import ImportKit

public struct ZuercherKantonalbankAdapter: PDFAdapter {
  public static let id = "zuercherkantonalbank"
  public static let priority = 550
  public static func matches(_ raw: String) -> Bool { isZuercherKantonalbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseZuercherKantonalbankPDF(raw, context: context)
  }
}
