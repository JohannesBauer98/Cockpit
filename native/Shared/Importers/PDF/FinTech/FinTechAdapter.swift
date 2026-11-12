import ImportKit

public struct FinTechAdapter: PDFAdapter {
  public static let id = "fintech"
  public static let priority = 1110
  public static func matches(_ raw: String) -> Bool { isFinTechDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFinTechPDF(raw, context: context)
  }
}
