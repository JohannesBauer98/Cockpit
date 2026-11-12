import ImportKit

public struct LimeTradingAdapter: PDFAdapter {
  public static let id = "limetrading"
  public static let priority = 880
  public static func matches(_ raw: String) -> Bool { isLimeTradingDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseLimeTradingPDF(raw, context: context)
  }
}
