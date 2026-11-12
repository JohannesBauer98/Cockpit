import ImportKit

public struct MorganStanleyAdapter: PDFAdapter {
  public static let id = "morganstanley"
  public static let priority = 670
  public static func matches(_ raw: String) -> Bool { isMorganStanleyDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseMorganStanleyPDF(raw, context: context)
  }
}
