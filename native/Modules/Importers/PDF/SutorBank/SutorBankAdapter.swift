import ImportKit

public struct SutorBankAdapter: PDFAdapter {
  public static let id = "sutorbank"
  public static let priority = 420
  public static func matches(_ raw: String) -> Bool { isSutorBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSutorBankPDF(raw, context: context)
  }
}
