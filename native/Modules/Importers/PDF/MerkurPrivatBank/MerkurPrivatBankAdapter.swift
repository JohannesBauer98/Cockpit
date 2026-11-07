import ImportKit

public struct MerkurPrivatBankAdapter: PDFAdapter {
  public static let id = "merkurprivatbank"
  public static let priority = 910
  public static func matches(_ raw: String) -> Bool { isMerkurPrivatBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseMerkurPrivatBankPDF(raw, context: context)
  }
}
