import ImportKit

public struct GladbacherBankAdapter: PDFAdapter {
  public static let id = "gladbacherbank"
  public static let priority = 850
  public static func matches(_ raw: String) -> Bool { isGladbacherBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseGladbacherBankPDF(raw, context: context)
  }
}
