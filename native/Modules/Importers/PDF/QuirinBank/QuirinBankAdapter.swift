import ImportKit

public struct QuirinBankAdapter: PDFAdapter {
  public static let id = "quirinbank"
  public static let priority = 440
  public static func matches(_ raw: String) -> Bool { isQuirinBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseQuirinBankPDF(raw, context: context)
  }
}
