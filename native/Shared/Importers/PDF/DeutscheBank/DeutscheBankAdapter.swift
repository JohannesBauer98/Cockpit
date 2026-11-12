import ImportKit

public struct DeutscheBankAdapter: PDFAdapter {
  public static let id = "deutschebank"
  public static let priority = 1090
  public static func matches(_ raw: String) -> Bool { isDeutscheBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDeutscheBankPDF(raw, context: context)
  }
}
