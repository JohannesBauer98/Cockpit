import ImportKit

public struct TradegateAdapter: PDFAdapter {
  public static let id = "tradegate"
  public static let priority = 1080
  public static func matches(_ raw: String) -> Bool { isTradegateDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseTradegatePDF(raw, context: context)
  }
}
