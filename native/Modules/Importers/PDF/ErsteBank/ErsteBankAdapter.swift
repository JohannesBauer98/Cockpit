import ImportKit

public struct ErsteBankAdapter: PDFAdapter {
  public static let id = "erstebank"
  public static let priority = 450
  public static func matches(_ raw: String) -> Bool { isErsteBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseErsteBankPDF(raw, context: context)
  }
}
