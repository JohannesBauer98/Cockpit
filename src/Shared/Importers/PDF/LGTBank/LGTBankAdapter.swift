import ImportKit

public struct LGTBankAdapter: PDFAdapter {
  public static let id = "lgtbank"
  public static let priority = 690
  public static func matches(_ raw: String) -> Bool { isLGTBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseLGTBankPDF(raw, context: context)
  }
}
