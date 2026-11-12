import ImportKit

public struct VolkswagenBankAdapter: PDFAdapter {
  public static let id = "volkswagenbank"
  public static let priority = 20
  public static func matches(_ raw: String) -> Bool { isVolkswagenBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVolkswagenBankPDF(raw, context: context)
  }
}
