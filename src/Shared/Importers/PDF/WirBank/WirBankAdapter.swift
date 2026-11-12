import ImportKit

public struct WirBankAdapter: PDFAdapter {
  public static let id = "wirbank"
  public static let priority = 720
  public static func matches(_ raw: String) -> Bool { isWirBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseWirBankPDF(raw, context: context)
  }
}
