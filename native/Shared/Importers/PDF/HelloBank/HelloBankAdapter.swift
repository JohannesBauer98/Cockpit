import ImportKit

public struct HelloBankAdapter: PDFAdapter {
  public static let id = "hellobank"
  public static let priority = 870
  public static func matches(_ raw: String) -> Bool { isHelloBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseHelloBankPDF(raw, context: context)
  }
}
