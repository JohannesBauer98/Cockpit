import ImportKit

public struct DegiroAdapter: PDFAdapter {
  public static let id = "degiro"
  public static let priority = 990
  public static func matches(_ raw: String) -> Bool { isDegiroDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDegiroPDF(raw, context: context)
  }
}
