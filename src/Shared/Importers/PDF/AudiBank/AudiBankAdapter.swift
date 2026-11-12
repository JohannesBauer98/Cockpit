import ImportKit

public struct AudiBankAdapter: PDFAdapter {
  public static let id = "audibank"
  public static let priority = 110
  public static func matches(_ raw: String) -> Bool { isAudiBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAudiBankPDF(raw, context: context)
  }
}
