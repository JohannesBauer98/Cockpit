import ImportKit

public struct N26Adapter: PDFAdapter {
  public static let id = "n26"
  public static let priority = 1100
  public static func matches(_ raw: String) -> Bool { isN26Document(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseN26PDF(raw, context: context)
  }
}
