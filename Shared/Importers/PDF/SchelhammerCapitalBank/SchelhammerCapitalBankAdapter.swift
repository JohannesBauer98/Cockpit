import ImportKit

public struct SchelhammerCapitalBankAdapter: PDFAdapter {
  public static let id = "schelhammercapitalbank"
  public static let priority = 460
  public static func matches(_ raw: String) -> Bool { isSchelhammerCapitalBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSchelhammerCapitalBankPDF(raw, context: context)
  }
}
