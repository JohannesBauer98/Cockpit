import ImportKit

public struct VDKBankAdapter: PDFAdapter {
  public static let id = "vdkbank"
  public static let priority = 920
  public static func matches(_ raw: String) -> Bool { isVDKBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVDKBankPDF(raw, context: context)
  }
}
