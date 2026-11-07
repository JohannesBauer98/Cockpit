import ImportKit

public struct CreditSuisseAdapter: PDFAdapter {
  public static let id = "creditsuisse"
  public static let priority = 560
  public static func matches(_ raw: String) -> Bool { isCreditSuisseDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseCreditSuissePDF(raw, context: context)
  }
}
