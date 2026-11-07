import ImportKit

public struct Trading212Adapter: PDFAdapter {
  public static let id = "trading212"
  public static let priority = 710
  public static func matches(_ raw: String) -> Bool { isTrading212Document(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseTrading212PDF(raw, context: context)
  }
}
