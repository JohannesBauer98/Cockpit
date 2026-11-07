import ImportKit

public struct ETradeAdapter: PDFAdapter {
  public static let id = "etrade"
  public static let priority = 250
  public static func matches(_ raw: String) -> Bool { isETradeDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseETradePDF(raw, context: context)
  }
}
