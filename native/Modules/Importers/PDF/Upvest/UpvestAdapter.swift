import ImportKit

public struct UpvestAdapter: PDFAdapter {
  public static let id = "upvest"
  public static let priority = 90
  public static func matches(_ raw: String) -> Bool { isUpvestDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseUpvestPDF(raw, context: context)
  }
}
