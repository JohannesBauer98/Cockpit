import ImportKit

public struct ArkeaDirectBankAdapter: PDFAdapter {
  public static let id = "arkeadirectbank"
  public static let priority = 650
  public static func matches(_ raw: String) -> Bool { isArkeaDirectBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseArkeaDirectBankPDF(raw, context: context)
  }
}
