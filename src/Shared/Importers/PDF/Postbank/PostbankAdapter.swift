import ImportKit

public struct PostbankAdapter: PDFAdapter {
  public static let id = "postbank"
  public static let priority = 1120
  public static func matches(_ raw: String) -> Bool { isPostbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parsePostbankPDF(raw, context: context)
  }
}
