import ImportKit

public struct SaxoBankAdapter: PDFAdapter {
  public static let id = "saxobank"
  public static let priority = 640
  public static func matches(_ raw: String) -> Bool { isSaxoBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSaxoBankPDF(raw, context: context)
  }
}
