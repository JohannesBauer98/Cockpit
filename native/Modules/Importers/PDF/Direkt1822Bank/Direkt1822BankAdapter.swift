import ImportKit

public struct Direkt1822BankAdapter: PDFAdapter {
  public static let id = "direkt1822bank"
  public static let priority = 350
  public static func matches(_ raw: String) -> Bool { isDirekt1822BankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDirekt1822BankPDF(raw, context: context)
  }
}
