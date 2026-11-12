import ImportKit

public struct StGallerKantonalbankAdapter: PDFAdapter {
  public static let id = "stgallerkantonalbank"
  public static let priority = 930
  public static func matches(_ raw: String) -> Bool { isStGallerKantonalbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseStGallerKantonalbankPDF(raw, context: context)
  }
}
