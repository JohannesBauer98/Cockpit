import ImportKit

public struct CryptoStatementsAdapter: PDFAdapter {
  public static let id = "cryptostatements"
  public static let priority = 410
  public static func matches(_ raw: String) -> Bool { CryptoStatementBank.identify(raw) != nil }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    guard let bank = CryptoStatementBank.identify(raw) else {
      var preview = ImportPreview(source: id)
      preview.errors = ["The document does not match this PDF adapter."]
      return preview
    }
    return parseCryptoStatementPDF(raw, bank: bank, context: context)
  }
}
