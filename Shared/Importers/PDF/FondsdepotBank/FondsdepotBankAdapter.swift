import ImportKit

public struct FondsdepotBankAdapter: PDFAdapter {
  public static let id = "fondsdepotbank"
  public static let priority = 490
  public static func matches(_ raw: String) -> Bool { isFondsdepotBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFondsdepotBankPDF(raw, context: context)
  }
}
