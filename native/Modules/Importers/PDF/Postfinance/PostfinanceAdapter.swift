import ImportKit

public struct PostfinanceAdapter: PDFAdapter {
  public static let id = "postfinance"
  public static let priority = 430
  public static func matches(_ raw: String) -> Bool { isPostfinanceDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parsePostfinancePDF(raw, context: context)
  }
}
