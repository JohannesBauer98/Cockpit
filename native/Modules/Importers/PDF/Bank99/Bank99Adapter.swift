import ImportKit

public struct Bank99Adapter: PDFAdapter {
  public static let id = "bank99"
  public static let priority = 130
  public static func matches(_ raw: String) -> Bool { isBank99Document(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBank99PDF(raw, context: context)
  }
}
