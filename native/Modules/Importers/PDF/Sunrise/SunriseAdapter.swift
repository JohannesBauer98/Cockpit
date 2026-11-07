import ImportKit

public struct SunriseAdapter: PDFAdapter {
  public static let id = "sunrise"
  public static let priority = 750
  public static func matches(_ raw: String) -> Bool { isSunriseDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSunrisePDF(raw, context: context)
  }
}
