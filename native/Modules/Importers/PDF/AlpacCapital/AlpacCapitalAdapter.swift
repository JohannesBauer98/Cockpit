import ImportKit

public struct AlpacCapitalAdapter: PDFAdapter {
  public static let id = "alpaccapital"
  public static let priority = 1020
  public static func matches(_ raw: String) -> Bool { isAlpacCapitalDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAlpacCapitalPDF(raw, context: context)
  }
}
