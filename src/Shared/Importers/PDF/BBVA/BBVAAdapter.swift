import ImportKit

public struct BBVAAdapter: PDFAdapter {
  public static let id = "bbva"
  public static let priority = 820
  public static func matches(_ raw: String) -> Bool { isBBVADocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBBVAPDF(raw, context: context)
  }
}
