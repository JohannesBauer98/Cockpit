import ImportKit

public struct C24Adapter: PDFAdapter {
  public static let id = "c24"
  public static let priority = 1010
  public static func matches(_ raw: String) -> Bool { isC24Document(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseC24PDF(raw, context: context)
  }
}
