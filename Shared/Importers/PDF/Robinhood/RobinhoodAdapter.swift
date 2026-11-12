import ImportKit

public struct RobinhoodAdapter: PDFAdapter {
  public static let id = "robinhood"
  public static let priority = 60
  public static func matches(_ raw: String) -> Bool { isRobinhoodDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRobinhoodPDF(raw, context: context)
  }
}
