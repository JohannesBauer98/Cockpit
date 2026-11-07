import ImportKit

public struct FordMoneyAdapter: PDFAdapter {
  public static let id = "fordmoney"
  public static let priority = 1060
  public static func matches(_ raw: String) -> Bool { isFordMoneyDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFordMoneyPDF(raw, context: context)
  }
}
