import ImportKit

public struct SimpelAdapter: PDFAdapter {
  public static let id = "simpel"
  public static let priority = 180
  public static func matches(_ raw: String) -> Bool { isSimpelDocument(raw) && !isSunriseDocument(raw, tradeOnly: true) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSimpelPDF(raw, context: context)
  }
}
