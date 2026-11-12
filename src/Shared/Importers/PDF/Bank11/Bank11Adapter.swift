import ImportKit

public struct Bank11Adapter: PDFAdapter {
  public static let id = "bank11"
  public static let priority = 1030
  public static func matches(_ raw: String) -> Bool { isBank11Document(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBank11PDF(raw, context: context)
  }
}
