import ImportKit

public struct DADATAdapter: PDFAdapter {
  public static let id = "dadat"
  public static let priority = 470
  public static func matches(_ raw: String) -> Bool { isDADATDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDADATPDF(raw, context: context)
  }
}
