import ImportKit

public struct DZBankGroupAdapter: PDFAdapter {
  public static let id = "dzbankgroup"
  public static let priority = 390
  public static func matches(_ raw: String) -> Bool { isDZBankGroupDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDZBankGroupPDF(raw, context: context)
  }
}
